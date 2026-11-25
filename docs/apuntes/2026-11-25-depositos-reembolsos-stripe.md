# 25-nov · Depósitos y retiros de fondos con Stripe

Rama `feat/ms11/pagos/depositos-reembolsos-stripe`. Va junto con ms06 (`feat/ms06/fondos/depositos-stripe`) y el frontend (`feat/frontend/fondos/depositos-stripe`).

## Por qué

Antes, un depósito no cobraba nada: el usuario escribía un monto y un código y ms06 sumaba el saldo. Ahora el dinero entra con tarjeta por Stripe Checkout (modo de prueba) y los retiros vuelven a la tarjeta con reembolsos.

## Decisiones

- **Stripe solo en ms11.** Se reutilizan el puerto `PasarelaPago`, el webhook firmado y la idempotencia por `evt_…`. ms06 sigue siendo el único que mueve saldo.
- **HTTP interno, sin colas nuevas.** ms06 → ms11 para crear el checkout y reembolsar; ms11 → ms06 para acreditar y revertir.
  - Así no se tocan inf04 ni inf05.
  - Stripe reemplaza al outbox como mecanismo de reintento: si ms06 falla, el webhook responde 503, el evento no se guarda y Stripe lo reenvía.
- **Doble sesión el mismo día.** Si el usuario paga dos sesiones el mismo día, la segunda choca con el límite del custodio. ms06 responde 409 y ms11 devuelve ese pago completo (depósito `rechazado`, `motivo_fallo` = código de ms06).
- **El motivo del rechazo de la tarjeta** (`decline_code` o `code` de `payment_intent.payment_failed`) se guarda para que la pantalla de regreso lo muestre. El depósito sigue `pendiente`: en Checkout el usuario puede reintentar con otra tarjeta.
- **Reembolsos de retiros.**
  - Se reparten entre los depósitos con saldo, del más nuevo al más viejo.
  - Se reserva y se guarda la fila **antes** de llamar a Stripe, para que `charge.refunded` no los tome como externos.
  - Si falla el primero, 409 y no hay retiro. Si falla uno posterior, se queda lo ya devuelto y el resto va por el custodio.
- **Reembolsos desde el Dashboard y contracargos** se revierten en ms06 con referencias únicas (`STRIPE_REEMBOLSO:<evt>`, `STRIPE_DISPUTA:<dp>`).

## Configuración en Stripe

Al endpoint del webhook (`https://accionesud.online/webhooks/stripe`) hay que agregarle estos eventos:
- `checkout.session.async_payment_succeeded`
- `checkout.session.async_payment_failed`
- `checkout.session.expired`
- `payment_intent.payment_failed`
- `charge.refunded`
- `charge.dispute.created`
- `refund.updated`
- `refund.failed`

## Verificación

En contenedores temporales (`ruby:3.4.11` + `postgres:17-alpine`):
- 82 pruebas sin fallos, con cobertura del 98,1 % de líneas y 86 % de ramas.
- RuboCop sin ofensas y Brakeman sin avisos.
- bundler-audit sin vulnerabilidades, después de subir puma 8.1.0 → 8.1.3 (GHSA-4v6q-hvv7-49h9 y GHSA-rhww-p99c-hgj9).
