# Analizador de uso de Claude Code y opencode

Muestra cuántos tokens gastan tus sesiones con Claude Code y opencode, cuánto cuestan y en qué momento se dispara el gasto.

Sirve para responder a preguntas como:

- ¿Qué sesiones me han salido más caras esta semana?
- ¿En qué punto de una sesión creció de golpe el contexto?
- ¿Qué parte del límite de mi plan de Claude equivale a esta sesión?
- ¿He mejorado? ¿Qué hago mal y qué puedo cambiar?

## Qué necesitas

- **Para Claude Code:** Bash, `awk` y [`jq`](https://jqlang.org/).
- **Para opencode y para el diagnóstico:** Python 3.
- **Para exportar a Excel (opcional):** Python 3 y `openpyxl`. Si falta, se genera un CSV.

No hay que instalar ni compilar nada más: ejecuta los comandos desde la carpeta del proyecto.

## Pregúntale a Claude cómo mejorar

Abre Claude Code en la carpeta de este proyecto y pregúntaselo con tus palabras:

> Mirando mis estadísticas de uso, ¿he mejorado? ¿Qué hago mal y qué puedo cambiar?

Claude compara tus últimos días con los anteriores, separa lo que decides tú de lo que decide el agente y te propone cambios concretos. No aplica ninguno sin tu permiso. También puedes pedirlo con `/optimizar-uso`.

La consulta gasta tokens de tu cuenta, y Claude recibe las cifras del diagnóstico. Para ver solo los datos, sin usar Claude:

```bash
./claude-diagnostico                   # últimos 7 días frente a los 7 anteriores
./claude-diagnostico --since-days 14   # 14 días frente a los 14 anteriores
```

De momento, el diagnóstico solo cubre Claude Code, no opencode.

### Indicadores, nivel y logros

```bash
./claude-gamificacion                  # últimos 7 días
./claude-gamificacion --since-days 30 --project mi-web
```

Cuatro paneles, cada uno con quién decide ese gasto:

1. **Peso muerto**: tokens fijos al arrancar (system prompt, herramientas, MCP, instrucciones y skills), qué parte del contexto reenviado suponen y avisos cuando suben de golpe, con las herramientas nuevas.
2. **Bolas de nieve**: cuántas peticiones y cuánto coste dispara cada prompt tuyo, por tipo de prompt, y los peores casos (sin mostrar su texto).
3. **Herramientas**: qué herramienta llena el contexto en cada proyecto, cuántas veces se reenvía su salida y cuánto cuesta.
4. **Higiene de contexto**: a qué altura cierras o compactas, cuánto se delega en subagentes y una puntuación de 0 a 100 por sesión.

Ganas XP por cada prompt resuelto sin bola de nieve y con el contexto bajo 150.000 tokens, y por cada sesión cerrada o compactada a tiempo: subir de nivel no depende de gastar más. La racha cuenta los días seguidos de uso con una puntuación de 70 o más. Los desgloses son estimaciones y que un prompt causara el gasto es una inferencia.

### Herramientas, MCP y skills: cargadas frente a usadas

```bash
./claude-herramientas                  # últimos 7 días
./claude-herramientas --since-days 30 --project mi-web --top 30
```

Compara lo que viaja en cada petición (herramientas del sistema, herramientas e instrucciones de cada servidor MCP, listado de skills y tipos de subagente) con lo que de verdad se llama, y estima cuánto cuesta reenviar lo que no se usa. Muestra un resumen por categoría, cada servidor MCP con sus herramientas usadas, la tabla de lo que más cuesta sin usarse, la lista de lo cargado y nunca usado, y lo que sí se usa (separando las skills que invocas tú con `/skill` de las que invoca el agente). Los tokens de cada definición son una estimación y que quitar algo ahorre su arrastre es una inferencia: puede hacer falta otro día.

### Ver el contexto mientras trabajas

`claude-statusline` es una barra de estado para Claude Code en la terminal. Muestra el contexto real y avisa al pasar de 150.000 tokens. Pídele a Claude que la instale, o cópiala a `~/.claude/` y añade esto a `~/.claude/settings.json`:

```json
"statusLine": { "type": "command", "command": "bash ~/.claude/claude-statusline" }
```

## Cómo se usa

### 1. Busca la sesión que te interesa

```bash
./claude-sessions                  # las de hoy
./claude-sessions --since-days 7   # las de los últimos 7 días
./claude-sessions --last 10        # las 10 más recientes
```

Cada fila es una sesión, con sus tokens y su coste. Los subagentes de Claude Code aparecen en filas aparte.

Para ver solo un proyecto, añade `--project` con parte de su nombre o de su ruta:

```bash
./claude-sessions --since-days 7 --project mi-web
```

Sin un filtro de fecha, solo busca en las sesiones de hoy.

### 2. Mira qué pasó dentro

Copia el identificador de la primera columna:

```bash
./claude-context-evolution 37ceff24           # turno a turno
./claude-context-evolution 37ceff24 --top 5   # solo los 5 mayores saltos
```

### Con opencode

Funciona igual, con sus propios comandos:

```bash
./opencode-sessions --last 10
./opencode-context-evolution ses_db01225
```

### Guardar los resultados

```bash
./claude-sessions --since-days 7 --excel            # Excel, en la carpeta exports/
./claude-sessions --since-days 7 --csv --out uso.csv
```

Las exportaciones pueden incluir fragmentos de tus prompts: revísalas antes de compartirlas.

Añade `--help` a cualquiera de estos comandos para ver todas sus opciones.

## Cómo leer las tablas

| Columna | Significado |
|---|---|
| `INPUT` | Tokens de entrada que no pasan por la caché |
| `CACHE+` | Tokens guardados en la caché |
| `CACHE~` | Tokens leídos de la caché, mucho más baratos |
| `OUTPUT` | Tokens que genera el modelo |
| `PREFIJO` | Contexto total enviado en ese turno |
| `Δ` | Cuánto creció el contexto desde el turno anterior: amarillo desde 3.000 tokens, rojo desde 10.000 |
| `COSTE` | Coste en dólares |
| `%5H` y `%SEM` | Parte del límite de 5 horas y del semanal a la que equivale ese coste (solo Claude Code) |

Dos consejos:

- **Compara por coste, no por tokens.** Una sesión con muchos tokens leídos de la caché puede ser más barata que otra más corta.
- **Si ves un salto grande, mira lo que ocurrió justo antes.** Suele venir de un prompt largo, un fichero leído entero o la salida extensa de una herramienta.

## De dónde salen los datos

De los archivos que Claude Code y opencode ya guardan en tu equipo. Los comandos solo los leen: no los modifican ni envían nada a Internet. Si le pides el análisis a Claude, lo que él lea sí se envía a Anthropic, como en cualquier conversación.

| | Claude Code | opencode |
|---|---|---|
| **Origen** | Historial de sesiones en `~/.claude/projects/` | Base de datos `opencode.db`, normalmente en `~/.local/share/opencode/` |
| **Tokens** | Los que registra cada respuesta | Los que registra cada respuesta |
| **Coste** | Estimado: tokens × precio de la API de cada modelo | El que guardó opencode (puede ser 0 con modelos gratuitos) |

**Si tienes una suscripción de Claude, el coste no es lo que pagas.** Es lo que habría costado ese uso a precio de API, y sirve para comparar unas sesiones con otras.

**Los porcentajes del plan también son estimaciones.** Anthropic no publica los límites en dólares, así que se deducen comparando el porcentaje de uso que Claude Code guarda en `~/.claude.json` con el coste de tus sesiones en ese mismo periodo. Si también usas Claude en otro equipo o en la web, serán menos precisos. Si aún no hay datos suficientes, aparecen vacíos.
