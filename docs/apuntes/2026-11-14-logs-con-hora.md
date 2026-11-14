# Logs de ms11 con hora — 14 nov 2026

## Problema

En *Administración → Alarmas*, ms11 y ms11-publicador salían con todas sus líneas ilegibles. Rails escribía con `TaggedLogging` y el formateador por defecto, que **no pone la hora** (`[request-id] Processing by …`). Puma tampoco la pone en sus propias líneas (`* Listening on …`). Sin hora, ms14 no puede normalizar ni ordenar la línea (AUD-211).

## Decisión

- **Formateador `FormatoLog`** (`lib/formato_log.rb`): una línea logfmt con la hora en UTC, por ejemplo `time=2026-11-14T00:15:43.193Z level=INFO msg="[req-id] Processing by …"`.
  - Es el mismo formato que `slog` de Go (ms03, ms13), así que ms14 lo reconoce sin una regla nueva.
  - El mensaje va entre comillas con `String#inspect`, así que una comilla o un salto de línea no parte la línea.
  - Las etiquetas de `TaggedLogging` (el `request_id`) quedan dentro de `msg`.
- **Dónde se usa:**
  - en `production.rb`, en el logger de Rails, que también usa el publicador del outbox (`rake outbox:publicar`);
  - en `puma.rb`, con `log_formatter`, para las líneas de arranque de Puma.

Desarrollo y pruebas no cambian.

## Verificación

- RuboCop (54 archivos, sin hallazgos), Brakeman (sin advertencias), bundler-audit (sin vulnerabilidades) y `ruby -wc`.
- **45 pruebas**, 5 de ellas nuevas en `test/lib/formato_log_test.rb`. Cobertura de líneas del 97,2 %.
- En producción simulada (Ruby 3.4.11 y PostgreSQL en Docker), `bin/rails runner` y el arranque de Puma escriben `time=… level=… msg="…"`.
- Las tres líneas `=> Booting Puma` que imprime `rails server` salen antes de cargar la configuración. En db15 quedan como continuación del registro anterior.
