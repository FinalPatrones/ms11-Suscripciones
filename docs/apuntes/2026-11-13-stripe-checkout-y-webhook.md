# 13-nov · Suscripción premium con Stripe (AUD-167)

## Decisiones

- **API de Stripe `2026-10-28.endive`** (la que fija la gema `stripe` 21). Se verificó en modo de prueba, con un cliente y una suscripción temporales que luego se borraron:
  - el fin del periodo está en `items.data[].current_period_end`; ya no está en la suscripción;
  - la factura apunta a su suscripción en `parent.subscription_details.subscription`, con la metadata copiada;
  - cancelar al final deja `cancel_at_period_end: true` y `cancel_at`;
  - al borrar queda `ended_at`.

  `Pasarelas::Normalizar` lee también los campos de las API anteriores.
- **Precio en cada Checkout (`price_data` + `product_data`)**, sin productos ni precios creados a mano en el panel. El monto sale de `Planes` (12 y 120 USD).
- **`subscription_data.metadata`** lleva `usuario_id` y `plan`. Así cada evento de la suscripción o de su factura se resuelve solo, aunque llegue antes que `checkout.session.completed`.
- **Eventos solo en las transiciones** que cambian el acceso premium. Stripe manda muchos `customer.subscription.updated`; repetir un estado no publica nada. Un evento de Stripe con `created` anterior al último aplicado se descarta.
- **Cancelar desde la API** aplica de inmediato la respuesta de Stripe con el mismo sincronizador. El webhook que llega después ya no encuentra transición, así que no se duplica `SuscripcionCancelada`.
- **Una sola base en producción** (`DATABASE_URL` de inf05). El esqueleto de Rails 8 pedía tres bases más para solid_cache, solid_queue y solid_cable, que inf05 no crea y ms11 no usa.
- **Redirecciones:** `success_url`, `cancel_url` y `return_url` solo se aceptan si son del origen `APP_URL`, para que el servicio no se pueda usar como redirección abierta.

## Verificación

- 40 pruebas y 97 % de cobertura de líneas. La firma del webhook se prueba con la verificación real de la gema.
- RuboCop, Brakeman y bundler-audit sin hallazgos.
- Imagen de producción con PostgreSQL y RabbitMQ locales:
  - las migraciones se aplican al arrancar;
  - Postman pasa 13 de 13;
  - un webhook firmado y enviado dos veces da una sola suscripción y un solo evento;
  - el publicador lo deja en `/critico` con `message_id = eventId`, `type`, `persistent` y JSON;
  - sin el exchange reintenta, y con SIGTERM sale limpio.
