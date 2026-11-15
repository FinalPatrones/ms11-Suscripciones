# Estado de Stripe para la administración (14-nov)

La pantalla de inicio del administrador decía que Stripe "aún no está implementado", aunque ms11
ya cobra con Stripe desde el 13-nov. Faltaba cómo ver su estado.

- `GET /suscripciones/admin/estado` (bajo `/suscripciones` para usar la ruta
  `/api/suscripciones` que ya tiene inf01): `Pasarelas::Stripe#estado` consulta
  `Stripe::Balance.retrieve` (solo lectura) y mide la latencia; `modo` sale del prefijo de la llave
  (`sk_live_`/`rk_live_` = real) y nunca se devuelve la llave. Suma las suscripciones por estado,
  las vigentes y la hora del último webhook recibido.
- Solo `ADMINISTRADOR` en `X-Usuario-Roles` (403); sin `X-Usuario-Id` válido, 401 (concern
  `Autenticado`).

Verificación: `make calidad` en `ruby:3.4` (RuboCop, Brakeman y bundler-audit sin hallazgos;
43 pruebas, cobertura de líneas 97,2 %). Postman local: las dos peticiones nuevas pasan; la de
"Webhook sin firma" falló solo porque la corrida local no tenía `STRIPE_WEBHOOK_SECRET`.
