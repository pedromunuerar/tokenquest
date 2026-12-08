# shellcheck shell=bash
# Funciones comunes de los scripts claude-*. Se carga con source, no se ejecuta.

export LC_NUMERIC=C

CLAUDE_JSON="${HOME}/.claude.json"
BACKUPS_DIR="${HOME}/.claude/backups"
MUESTRAS_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/analizador-claude/muestras-limites.tsv"

# --- Precios ---
# USD por millón de tokens: p_i = entrada, p_r = lectura de caché, p_o = salida.
# La escritura de caché es siempre entrada x1,25 (5 min) o x2 (1 h).
# Fuente: https://platform.claude.com/docs/en/about-claude/pricing (2026-12-08)
# Modelo desconocido -> tarifa de Opus 5, con aviso por stderr.
# shellcheck disable=SC2016
AWK_COSTE='
  function precio(m, prefijo) {
    if      (m ~ /(fable|mythos)-5-2/)   { p_i=8;    p_r=0.20; p_o=40 }
    else if (m ~ /(fable|mythos)-5-1/)   { p_i=10;   p_r=0.25; p_o=50 }
    else if (m ~ /(fable|mythos)-5/)     { p_i=10;   p_r=1.00; p_o=50 }
    else if (m ~ /opus-5-5/)             { p_i=4;    p_r=0.20; p_o=20 }
    else if (m ~ /opus-(5|4-[5-8])/)     { p_i=5;    p_r=0.50; p_o=25 }
    else if (m ~ /opus-4/)               { p_i=15;   p_r=1.50; p_o=75 }
    else if (m ~ /sonnet-5-5/)           { p_i=2;    p_r=0.10; p_o=10 }
    else if (m ~ /sonnet-5/)             { p_i=2;    p_r=0.20; p_o=10 }
    else if (m ~ /sonnet-4/)             { p_i=3;    p_r=0.30; p_o=15 }
    else if (m ~ /haiku-5-5/) {
      if (prefijo > 100000)              { p_i=0.50; p_r=0.05; p_o=2.50 }
      else                               { p_i=0.10; p_r=0.01; p_o=0.50 }
    }
    else if (m ~ /haiku-4-5/)            { p_i=1;    p_r=0.10; p_o=5 }
    else {
      p_i=5; p_r=0.50; p_o=25
      if (m != "<synthetic>" && !(m in avisado)) {
        avisado[m] = 1
        print "Aviso: modelo sin tarifa conocida (" m "); se calcula como Opus 5." > "/dev/stderr"
      }
    }
  }
  function coste(m, inp, cc, cc5, cc1, cr, out, speed, geo,    mult) {
    # Sin desglose 5 min / 1 h, toda la escritura se trata como de 5 min
    if (cc > 0 && cc5 + cc1 == 0) cc5 = cc
    precio(m, inp + cc + cr)
    mult = (speed == "fast" ? 2 : 1) * (geo == "us" ? 1.1 : 1)
    return mult * (inp*p_i + cc5*p_i*1.25 + cc1*p_i*2 + cr*p_r + out*p_o) / 1000000
  }
'

# --- Mensajes ---
# Una fila TSV por respuesta: Claude Code repite message.id y usage en varias líneas.
# Campos: id ts modelo input cache_create cc_5m cc_1h cache_read output speed geo
mensajes_unicos() {
  jq -Rr '
    fromjson? | select(type=="object" and .type=="assistant" and .message.usage) |
    .message.usage as $u |
    [ (.message.id // .uuid), (.timestamp // ""), (.message.model // "unknown"),
      ($u.input_tokens // 0), ($u.cache_creation_input_tokens // 0),
      ($u.cache_creation.ephemeral_5m_input_tokens // 0),
      ($u.cache_creation.ephemeral_1h_input_tokens // 0),
      ($u.cache_read_input_tokens // 0), ($u.output_tokens // 0),
      ($u.speed // ""), ($u.inference_geo // "")
    ] | @tsv
  ' "$@" | awk -F'\t' '
    !($1 in fila) { orden[++n] = $1 }
    { fila[$1] = $0 }
    END { for (i = 1; i <= n; i++) print fila[orden[i]] }'
}

# --- Límites del plan (ESTIMACIÓN) ---
# Anthropic no publica los límites en USD ni en tokens. Claude Code guarda en
# ~/.claude.json el % oficial consumido en cada ventana; dividiendo el coste API
# local de esa ventana entre ese % se obtiene a cuántos USD equivale el 100 %.
# Las muestras se conservan en MUESTRAS_FILE, porque Claude Code las sobrescribe
# (a menudo con un 0 % de la ventana de 5 h, que no sirve para calcular).

# Referencia fija para detectar cambios en el plan. No interviene en los porcentajes.
# Medida el 2026-12-08 con Opus 5.5 y los precios de esa fecha: 5 h al 6,5 %
# (2,25 $ de gasto) y semana al 16,8 % (48,72 $). No actualizar salvo que se pida.
REF_FECHA="08/12/2026"
REF_5H=34.67
REF_SEMANA=290.02
REF_AVISO=15      # % de diferencia a partir del cual se avisa
REF_MIN_PCT=5     # la muestra comparada debe llegar a este % de la ventana

# Campos: tipo  epoch_muestra  porcentaje  epoch_reinicio
leer_muestras() {
  local f
  if [ -f "$MUESTRAS_FILE" ]; then cat "$MUESTRAS_FILE"; fi
  for f in "$CLAUDE_JSON" "$BACKUPS_DIR"/.claude.json.backup.*; do
    [ -f "$f" ] || continue
    jq -r '
      .cachedUsageUtilization | select(.fetchedAtMs) | . as $c |
      (["5h", .utilization.five_hour], ["semana", .utilization.seven_day]) |
      . as [$tipo, $v] | select($v.resets_at) |
      [ $tipo, ($c.fetchedAtMs / 1000 | floor), ($v.utilization_precise // $v.utilization // 0),
        ($v.resets_at[0:19] + "Z" | fromdateiso8601) ] | @tsv
    ' "$f" 2>/dev/null || true
  done
}

# USD a los que equivale el 100 % según una muestra. Argumentos: tipo epoch pct reinicio
limite_muestra() {
  local dur ini fin
  if [ "$1" = 5h ]; then dur=$((5*3600)); else dur=$((7*86400)); fi
  ini=$(date -u -d "@$(($4 - dur))" +%Y-%m-%dT%H:%M:%S)
  fin=$(date -u -d "@$2" +%Y-%m-%dT%H:%M:%S)
  find "$PROJECTS_DIR" -name '*.jsonl' -newermt "@$(($4 - dur))" -exec cat {} + \
    | mensajes_unicos | awk -F'\t' -v ini="$ini" -v fin="$fin" -v pct="$3" "$AWK_COSTE"'
      $2 >= ini && $2 <= fin { s += coste($3,$4,$5,$6,$7,$8,$9,$10,$11) }
      END { if (s > 0) printf "%.4f", s * 100 / pct }' 2>/dev/null
}

# Define LIM_5H y LIM_SEMANA (USD, vacío si no hay muestra) e INFO_5H / INFO_SEMANA.
# ULT_5H y ULT_SEMANA son el límite según la muestra más reciente, para compararlo con
# la referencia: la de mayor % puede ser anterior a un cambio de plan y ocultarlo.
calcular_limites() {
  LIM_5H=""; LIM_SEMANA=""; INFO_5H="sin muestra"; INFO_SEMANA="sin muestra"
  ULT_5H=""; ULT_SEMANA=""
  local muestras tipo epoch pct reinicio usd info mejor ultima ult e2 p2 r2
  # Por debajo del 2 % el redondeo pesa demasiado; con más de 28 días ya no
  # es seguro que sigan existiendo los JSONL de esa ventana. Al 100 % el valor
  # puede estar topado y no reflejar todo el gasto.
  muestras=$(leer_muestras | awk -F'\t' -v min="$(( $(date +%s) - 28*86400 ))" \
    'NF == 4 && $3 >= 2 && $3 < 100 && $2 >= min && $2 <= $4' | sort -u)
  [ -n "$muestras" ] || return 0
  { mkdir -p "$(dirname "$MUESTRAS_FILE")" && printf '%s\n' "$muestras" > "$MUESTRAS_FILE"; } 2>/dev/null \
    || echo "Aviso: no se pueden guardar las muestras de límites en $MUESTRAS_FILE" >&2

  # Se usa la muestra de mayor %, la menos afectada por el redondeo; a igualdad, la más reciente.
  for tipo in 5h semana; do
    mejor=$(awk -F'\t' -v t="$tipo" '$1 == t' <<< "$muestras" | sort -t$'\t' -k3,3n -k2,2n | tail -n 1)
    [ -n "$mejor" ] || continue
    IFS=$'\t' read -r _ epoch pct reinicio <<< "$mejor"
    usd=$(limite_muestra "$tipo" "$epoch" "$pct" "$reinicio")

    ultima=$(awk -F'\t' -v t="$tipo" -v m="$REF_MIN_PCT" '$1 == t && $3 >= m' <<< "$muestras" \
      | sort -t$'\t' -k2,2n | tail -n 1)
    ult=""
    if [ "$ultima" = "$mejor" ]; then ult=$usd
    elif [ -n "$ultima" ]; then
      IFS=$'\t' read -r _ e2 p2 r2 <<< "$ultima"
      ult=$(limite_muestra "$tipo" "$e2" "$p2" "$r2")
    fi
    if [ "$tipo" = 5h ]; then ULT_5H=$ult; else ULT_SEMANA=$ult; fi

    [ -n "$usd" ] || continue
    info=$(printf '100%% ≈ %.2f$ (muestra: %s%% el %s)' "$usd" "$pct" "$(date -d "@$epoch" '+%d/%m %H:%M')")
    if [ "$tipo" = 5h ]; then LIM_5H=$usd; INFO_5H=$info; else LIM_SEMANA=$usd; INFO_SEMANA=$info; fi
  done
}

# Compara la muestra más reciente con la referencia del proyecto
imprimir_referencia() {
  local tipo ref ult dif aviso=""
  printf "%sReferencia %s:%s" "$C_DIM" "$REF_FECHA" "$C_RESET"
  for tipo in "5 h" semana; do
    if [ "$tipo" = "5 h" ]; then ref=$REF_5H; ult=$ULT_5H; else ref=$REF_SEMANA; ult=$ULT_SEMANA; fi
    if [ -z "$ult" ]; then printf "  %s: %.2f$ (sin muestra ≥ %s%%)" "$tipo" "$ref" "$REF_MIN_PCT"; continue; fi
    dif=$(awk -v u="$ult" -v r="$ref" 'BEGIN { d = sprintf("%.0f", (u/r - 1) * 100) + 0; printf "%d", d }')
    printf "  %s: %.2f$ → última muestra %.2f$ (%+d%%)" "$tipo" "$ref" "$ult" "$dif"
    if [ "$dif" -le "-$REF_AVISO" ]; then aviso+="  El límite de $tipo parece haber BAJADO un ${dif#-} %."$'\n'
    elif [ "$dif" -ge "$REF_AVISO" ]; then aviso+="  El límite de $tipo parece haber SUBIDO un $dif %."$'\n'; fi
  done
  echo
  if [ -n "$aviso" ]; then
    printf "%s%s  Antes de darlo por hecho, descarta uso fuera de este equipo, otros modelos o cambios de precios.%s\n" \
      "$C_YELLOW" "$aviso" "$C_RESET"
  fi
}

# Imprime el aviso de la tabla sobre los porcentajes
imprimir_limites() {
  printf "%sLímites estimados:%s 5 h: %s   semana: %s\n" "$C_DIM" "$C_RESET" "$INFO_5H" "$INFO_SEMANA"
  imprimir_referencia
  if [ -z "$LIM_5H" ]; then
    printf "%s  Para calcular el %% de 5 h, abre /usage en Claude Code con la ventana ya empezada (≥ 2 %%) y repite.%s\n" \
      "$C_DIM" "$C_RESET"
  fi
  echo
}

# --- Formato ---
tsv_a_csv() {
  awk -F'\t' 'BEGIN { OFS="," } {
    for (i = 1; i <= NF; i++) {
      gsub(/"/, "\"\"", $i)
      if ($i ~ /[,"\r]/) $i = "\"" $i "\""
    }
    $1 = $1   # fuerza a recomponer la fila con comas
    print
  }'
}

fmt_num() {
  local n=${1%%.*} s="" o=""
  if [[ $n == -* ]]; then s="-"; n=${n#-}; fi
  while [ ${#n} -gt 3 ]; do o=".${n: -3}$o"; n=${n:0:${#n}-3}; done
  printf '%s%s%s' "$s" "$n" "$o"
}

fmt_pct() {
  if [ -n "$1" ]; then printf '%.2f%%' "$1"; else printf -- '-'; fi
}
