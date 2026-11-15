# Backlog — ms11 Suscripciones

## Hecho

- [x] 15-nov · Corrige `GET /suscripciones/admin/estado`: mostraba "Stripe rechazó la llave" con una llave válida porque `Balance.retrieve` recibía la llave como `params`. La prueba imita la firma real de la gema y verifica que no cambie. Rama `fix/ms11/administracion/estado-stripe-llave`. Apunte `2026-11-15-estado-stripe-llave.md`.
- [x] 14-nov · `GET /suscripciones/admin/estado` (UI-ADM-08): Stripe (saldo de solo lectura, latencia, modo, webhook) y suscripciones por estado, solo ADMINISTRADOR. Rama `feat/ms11/administracion/estado-stripe`. Apunte `2026-11-14-estado-stripe.md`.
- [x] 14-nov · Logs con hora en UTC (logfmt `time=… level=… msg="…"`, `lib/formato_log.rb`) en Rails, el publicador del outbox y Puma, para que ms14 los normalice desde db15 (AUD-211). Rama `fix/ms11/logs/formato-con-hora`.
- [x] 13-nov · **AUD-167 (S6-01):** planes (USD 12/mes, 120/año), Stripe Checkout, estado, cancelación al final del periodo, portal de cliente, historial de pagos y `/webhooks/stripe` con firma verificada e idempotencia por `evt_…`. Outbox con E20 `SuscripcionActivada`, E21 `SuscripcionCancelada` y E22 `PagoFallido`, publicado en `/critico` por `rake outbox:publicar`. Base de producción por `DATABASE_URL`; sin solid_cache/queue/cable. OpenAPI en `/docs/`, `Makefile`, colección Postman y SimpleCov ≥ 80 %. Apunte `2026-11-13-stripe-checkout-y-webhook.md`.
- [x] 12-nov · Gemas con avisos de seguridad actualizadas (PR #9).

## Pendiente

- [ ] AUD-203 (frontend de Carlos): pantalla de planes, checkout y estado. `success_url` por defecto: `/app/perfil?suscripcion=exito`.
- [ ] Reembolsos y disputas (`charge.refunded`, `charge.dispute.*`): hoy no cambian el acceso.
- [ ] Al pasar a modo real de Stripe: cuenta verificada, llaves `live` y nuevo endpoint del webhook.
