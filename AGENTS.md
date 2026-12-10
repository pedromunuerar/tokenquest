# AGENTS.md

## Objetivo

Analizar y auditar el uso de asistentes de programación (Claude Code y opencode): tokens, coste y decisiones de uso.

El programador debe poder ver **qué coste tienen sus decisiones y cuál las del agente**. Un total por sesión no basta: cada cambio debería ayudar a responder qué provocó el gasto, quién lo decidió y qué alternativa habría sido más barata.

| Decisiones del programador | Decisiones del agente |
|---|---|
| Modelo y nivel de esfuerzo | Qué ficheros lee, y si los lee enteros |
| Alargar una sesión o empezar otra (`/clear`, `/compact`) | Salidas de herramientas voluminosas |
| Prompts ambiguos que obligan a rehacer trabajo | Reintentos, relecturas y pasos redundantes |
| MCP, skills e instrucciones cargadas en cada petición | Lanzar subagentes |
| Pausas que dejan caducar la caché | Llamadas en serie que podían ir en paralelo |

La tabla es el marco de análisis. `claude-diagnostico`, `claude-gamificacion` y `claude-herramientas` miden parte de ella y la skill `optimizar-uso` la interpreta; la atribución sigue siendo una inferencia.

## Scripts

| Script | Lenguaje | Fuente | Qué muestra |
|---|---|---|---|
| `claude-sessions` | Bash + jq + awk | `~/.claude/projects/**/*.jsonl` | Tokens, coste estimado y % de los límites del plan por sesión |
| `claude-context-evolution` | Bash + jq + awk | Un `.jsonl` | Contexto, coste y % de los límites turno a turno, y saltos (Δ) |
| `claude-diagnostico` | Python + `claude-comun.sh` | `~/.claude/projects/**/*.jsonl` | Dos periodos comparados y dónde hay margen de ahorro |
| `claude-gamificacion` | Python + `claude-diagnostico` | `~/.claude/projects/**/*.jsonl` | Peso muerto, bolas de nieve, herramientas e higiene de contexto, con nivel, racha y logros |
| `claude-herramientas` | Python + `claude-diagnostico` | `~/.claude/projects/**/*.jsonl` | Herramientas del sistema, MCP, skills y subagentes cargados frente a usados, y coste de arrastrar los que no se usan |
| `claude-statusline` | Bash + jq | JSON de Claude Code por stdin | Barra de estado con el contexto real |
| `opencode-sessions` | Python | `opencode.db` (SQLite) | Tokens y coste registrado por sesión |
| `opencode-context-evolution` | Python | `opencode.db` (SQLite) | Contexto turno a turno y saltos (Δ) |

Si preguntan si han mejorado, qué hacen mal o cómo optimizar su cuenta, usa la skill `optimizar-uso` (`.claude/skills/optimizar-uso/SKILL.md`).

`claude-comun.sh` contiene lo que comparten los `claude-*` (precios, deduplicación, límites, CSV) y debe estar en su misma carpeta.

`opencode.db` se busca en `$OPENCODE_DATA_DIR`, `$XDG_DATA_HOME/opencode` o `~/.local/share/opencode`, en ese orden.

```bash
./claude-sessions --since-days 7              # localizar las sesiones caras
./claude-context-evolution <session-id> --top 5   # ver sus mayores saltos
./opencode-sessions --last 10
./opencode-context-evolution <session-id>
```

Los `*-sessions` y `*-context-evolution` aceptan `--raw`, `--json`, `--csv`, `--excel`, `--out` y `--help`; `claude-diagnostico`, `claude-gamificacion` y `claude-herramientas`, solo `--json` y `--help` (más `--since-days` y `--project`). No hay compilación. `--excel` necesita `openpyxl`; si falta, se genera un CSV.

## Cómo interpretar los datos

- **Prefijo** = `input + cache_create + cache_read`: el contexto enviado en una petición.
- **Δ** = prefijo actual menos el anterior. Amarillo desde 3.000 tokens, rojo desde 10.000. Suele deberse a lo que entró *antes* de esa petición (prompt, resultado de herramienta), no a las herramientas que aparecen en su misma fila.
- **El prefijo acumulado no es el tamaño del contexto**: suma el contexto reenviado en cada petición.
- **Los tipos de token no cuestan lo mismo**. Compara en USD, no por total de tokens: la lectura de caché es mucho más barata que la escritura o la salida.
- **Un mensaje `user` en el JSONL no siempre es del programador**: también lo son los resultados de herramientas y el texto inyectado por el cliente. Distínguelos antes de atribuir una decisión.
- **Peso fijo** = prefijo de la primera petición menos el primer prompt. Su desglose (system prompt, herramientas, MCP, resto) sale de los registros `api-request-shape` y se estima a 3,3 caracteres por token, calibrado con sesiones reales.
- **Prompt del programador**: mensaje `user` sin `isMeta`, sin `tool_result` y con texto que no empieza por una etiqueta inyectada (`<ide_…>`, `<task-notification>`…). Las peticiones de un prompt, incluidas las de sus subagentes, son las que hay hasta el siguiente.
- **Cargado frente a usado** (`claude-herramientas`): lo cargado sale de las herramientas de `api-request-shape` y de los adjuntos `skill_listing`, `deferred_tools_delta`, `mcp_instructions_delta` y `agent_listing_delta`; lo usado, de los `tool_use` (`Skill`, `Agent`…) y de los `/comando` del programador que coinciden con una skill. Una herramienta diferida solo arrastra su nombre hasta que `ToolSearch` carga su definición. **Arrastre** = tokens estimados de la definición × precio de cada petición; «sin uso» es el arrastre en sesiones (con sus subagentes) donde no se llamó. Que quitarla ahorre esa cifra es una inferencia.
- **Los subagentes de Claude Code** tienen su propio JSONL en `<sesión>/subagents/`. Su coste pertenece a la sesión principal, aunque `claude-sessions` los lista como filas aparte.

- **`pct_5h` y `pct_semana` son estimaciones**: coste API dividido entre el límite del plan en USD, que Anthropic no publica. Se deduce del % oficial que Claude Code guarda en `~/.claude.json` y del coste local de esa misma ventana. Suponen que la cuota se consume en proporción al precio API y que no hay uso fuera de este equipo. Miden a cuánta cuota equivale el coste, no cuánta queda: una sesión de varias ventanas puede superar el 100 % de 5 h.
- **Sin muestra de al menos un 2 %, el porcentaje queda vacío** (`null` en JSON). Las muestras se guardan en `~/.local/state/analizador-claude/`. De los últimos 28 días se usa la de mayor porcentaje (sin llegar al 100 %), no la más reciente; tras cambiar de plan, las anteriores dejan de valer y hay que borrarlas.
- **Referencia del plan (08/12/2026, Opus 5.5): 100 % de 5 h ≈ 34,67 $; 100 % de la semana ≈ 290,02 $.** Está fijada en `claude-comun.sh` (`REF_*`) y no interviene en los porcentajes. La tabla la compara con la muestra más reciente de al menos un 5 % y avisa si difiere un 15 % o más: si baja, el mismo gasto consume más cuota y el plan puede haberse recortado. Es un indicio, no una prueba: también influyen el uso en otros equipos, otros modelos y los cambios de precios. No la actualices salvo que el usuario lo pida.

## Reglas de cálculo

- **Cuenta cada respuesta una sola vez.** Claude Code escribe varias líneas JSONL con el mismo `message.id` y repite `usage` en cada una. Deduplica por `message.id` antes de sumar, pero conserva las `tool_use` de todas las líneas.
- **Precio por mensaje, según su modelo**: una sesión puede mezclar varios. Separa la escritura de caché de 5 min y la de 1 h.
- **No inventes precios.** Compruébalos en la tarifa oficial antes de cambiarlos. Están en `claude-comun.sh`. Un modelo desconocido se calcula como Opus 5, con un aviso por stderr.
- **Distingue coste estimado y registrado.** El de Claude Code lo estimamos a precio de API, y con suscripción no equivale a lo facturado. El de opencode es el que guarda su base de datos; 0 puede ser un modelo gratuito.
- **Distingue dato e inferencia.** Los tokens se miden; que una decisión causara el gasto es una interpretación y debe presentarse como tal.

## Convenciones

- Textos de interfaz, comentarios y documentación en español.
- Mantén alineados los scripts `claude-*` y `opencode-*`: mismas opciones, columnas equivalentes y mismos umbrales de color. `claude-diagnostico`, `claude-gamificacion`, `claude-herramientas` y `claude-statusline` aún no tienen equivalente en opencode. Los porcentajes de límite solo existen en los `claude-*`.
- Solo biblioteca estándar de Python, salvo `openpyxl` como opcional.
- Los datos van a stdout y los avisos a stderr, para poder encadenar `--raw` y `--json`.
- `--raw`, `--json` y `--csv` son interfaces: no renombres ni reordenes campos sin avisar.

## Privacidad

- Las sesiones contienen prompts, código, rutas y posibles secretos. No las envíes a servicios externos ni copies su contenido en documentación, tests o commits.
- `~/.claude` y la base de datos de opencode son de **solo lectura** para los scripts. Un agente solo puede cambiar la configuración de `~/.claude` si el usuario aprueba ese cambio concreto. Abre SQLite con `mode=ro`.
- Las exportaciones van a `exports/`, ignorado por git. Para tests, usa datos sintéticos.

## Verificación

No hay tests automáticos. Tras un cambio:

1. Ejecuta `bash -n` en los scripts Bash, o `--help` en los de Python.
2. Prueba todos los formatos de salida afectados con una sesión real.
3. Si cambian los cálculos, contrasta los totales de una sesión pequeña con un recuento independiente sobre los datos originales.

Al explorar sesiones, filtra con `jq` o `--top` en lugar de volcar el JSONL completo: leerlo entero también consume tokens.
