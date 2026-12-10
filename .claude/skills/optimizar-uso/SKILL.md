---
name: optimizar-uso
description: Diagnostica el uso de Claude Code de esta persona con sus datos locales y propone mejoras concretas. Úsala cuando pregunte si ha mejorado, qué hace mal, por qué gasta tanto, por qué agota los límites del plan o cómo optimizar su cuenta, sus tokens o su coste.
---

# Optimizar el uso de Claude Code

Responde a tres preguntas: ¿ha mejorado?, ¿qué le cuesta más y quién lo decide?, ¿qué cambio concreto le conviene?

## 1. Mide

Desde la raíz del repositorio:

```bash
./claude-diagnostico                  # últimos 7 días frente a los 7 anteriores
./claude-diagnostico --since-days 14  # o el periodo que pida; --project NOMBRE para un proyecto
```

Para ver qué prompts disparan bucles largos, qué herramienta llena el contexto o si el peso fijo ha subido, añade `./claude-gamificacion --json` (mismas opciones). Para saber qué MCP, skills o herramientas están cargados sin usarse y cuánto cuesta arrastrarlos, `./claude-herramientas --json` (mismas opciones).

Si un periodo tiene muy pocos datos, prueba otro corte o compara por días. Solo si hace falta explicar una sesión cara, usa `./claude-context-evolution <id> --top 5`. No vuelques los JSONL: gastan tokens y contienen datos privados.

Antes de proponer ajustes, mira lo que ya existe, sin imprimir ficheros enteros que puedan tener secretos:

```bash
jq '{model, effortLevel, statusLine}' ~/.claude/settings.json
```

## 2. Interpreta

- **¿Ha mejorado?** Mira el coste por petición y el contexto, no solo el total: gastar menos puede ser haber trabajado menos. Muchas sesiones cortas suben el coste por petición, porque el arranque se reparte entre pocas. Si cambió el tipo de trabajo o hay pocos datos, dilo.
- **Qué límite aprieta.** Un gasto alto en 5 h con la semana holgada pide repartir el trabajo o abaratar esas horas. Los porcentajes del plan son estimaciones.
- **Los ahorros son máximos y se solapan: no los sumes.** El del modelo supone que el más barato usa los mismos tokens y no hay que repetir nada.
- **Reiniciar también cuesta.** Compara lo que cuesta volver a orientarse con lo que se ahorra en cada petición restante. Si quedan pocas, es mejor terminar.
- **Dato o inferencia.** Los tokens se miden; quién causó el gasto se interpreta. Las herramientas previas a un salto son un indicio.
- **No busques un problema en cada métrica.** Si algo está bien, dilo o no lo menciones.

## 3. Propón

Elige solo lo que respalden sus datos:

| Si los datos muestran | Propuesta |
|---|---|
| Mucho gasto en contexto alto | `/clear` al cambiar de tarea, `/compact` al seguir con la misma; instalar `claude-statusline` |
| Casi todo en un modelo caro | Un modelo más barato para tareas mecánicas, elegido al empezar la sesión |
| La salida pesa mucho en el coste | Bajar el esfuerzo en tareas sencillas |
| Salidas grandes de Bash o Read | Regla en el `CLAUDE.md` del proyecto: limitar las salidas, guardar las largas en un fichero y leer por tramos |
| Casi siempre una llamada por respuesta | Regla en `CLAUDE.md`: agrupar en una respuesta las llamadas independientes |
| Contexto inicial alto | Revisar con `/context` qué MCP, skills e instrucciones se cargan, y quitar lo que no use |
| Caché rehecha por pausas o cambios de modelo | `/clear` al volver de una pausa larga; no cambiar de modelo a mitad de sesión |
| Muchas sesiones de pocas peticiones | Encadenar las preguntas sobre el mismo tema |
| Saltos tras `Skill`, `WebFetch` o un MCP | Pedirlo solo cuando haga falta, o acotar lo que devuelve |

Comprueba en la documentación oficial cualquier ajuste, hook o comando del que no estés seguro.

## 4. Responde

En el idioma de la persona, con este orden:

1. Si ha mejorado, en una frase, con una tabla breve de antes y ahora.
2. De tres a cinco mejoras, por impacto. En cada una: el dato, quién lo decide (programador o agente), qué hacer y el ahorro aproximado si se puede calcular.
3. Los cambios técnicos que puedes aplicar tú, con el texto o el fichero exacto, y una pregunta para confirmar.

**No modifiques nada sin un sí explícito.** Para instalar la barra de estado, copia `claude-statusline` a `~/.claude/` y añade esto a `~/.claude/settings.json`, conservando el resto. Si ya tiene otra barra, pregunta antes de sustituirla. Se ve en la terminal, no en el panel de VS Code.

```json
"statusLine": { "type": "command", "command": "bash ~/.claude/claude-statusline" }
```

No cites prompts ni código de sus sesiones, ni envíes sus datos a servicios externos.
