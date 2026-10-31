# Endpoints — ms11 Suscripciones

Documentación de los endpoints del microservicio **ms11 · Suscripciones** (dominio *Cuenta*
de *Acciones UD*). La especificación formal está en [`openapi.yaml`](./openapi.yaml)
(OpenAPI 3.0.3); este README la resume en lenguaje llano.

> **Estado: borrador.** Los contratos de ms11 aún no están cerrados. Los esquemas de
> petición y respuesta del `openapi.yaml` son una propuesta a partir de
> [`../../contratos.md`](../../contratos.md), el [README del servicio](../../README.md) y
> el catálogo de arquitectura; se ajustarán durante el desarrollo.

## Qué hace el servicio

Gestiona el **plan premium** del usuario: catálogo de planes, cobro recurrente con
**Stripe** (modo de prueba, ext07), estado de la suscripción, cancelación, portal de
cliente e historial de pagos. Stripe es la fuente de verdad del estado del pago; ms11
refleja ese estado y publica eventos para que el resto del sistema habilite o deshabilite
las funciones premium.

## Convenciones

- **Rutas públicas** (`/suscripciones/*`): se exponen como `/api/<ruta>` a través de inf01
  (Nginx) y **requieren el JWT** emitido por ms01. Se envía en la cabecera
  `Authorization: Bearer <token>`.
- **Webhooks** (`/webhooks/*`): rutas **públicas sin JWT**. Se validan con la **firma** del
  proveedor (cabecera `Stripe-Signature`).
- Los montos se expresan en USD. Planes: **mensual USD 12** y **anual USD 120**.

## Resumen de endpoints

| Método | Ruta | Acceso | Descripción |
|---|---|---|---|
| GET | `/suscripciones/planes` | JWT | Planes disponibles. |
| POST | `/suscripciones/checkout` | JWT | Crea la sesión de pago y devuelve la URL. |
| GET | `/suscripciones/me` | JWT | Estado actual de la suscripción. |
| POST | `/suscripciones/me/cancelar` | JWT | Cancela la renovación. |
| POST | `/suscripciones/portal` | JWT | URL del portal de cliente de Stripe. |
| GET | `/suscripciones/me/pagos` | JWT | Historial de pagos. |
| POST | `/webhooks/stripe` | Firma Stripe | Eventos de Stripe. |

## Detalle

### GET `/suscripciones/planes`

Devuelve el catálogo de planes disponibles (mensual y anual) con su precio y el
identificador de precio de Stripe.

- **Respuesta 200:** `{ "planes": [ Plan, ... ] }`.
- Cada `Plan` incluye `id`, `nombre`, `intervalo` (`mensual` | `anual`), `precio`
  (`monto`, `moneda`) y `stripe_price_id`.

### POST `/suscripciones/checkout`

Crea una sesión de **Stripe Checkout** para el plan indicado y devuelve la URL a la que se
redirige al usuario para pagar. La activación de la suscripción ocurre **de forma
asíncrona** cuando Stripe notifica por webhook.

- **Cuerpo:** `plan_id` (requerido), `success_url`, `cancel_url` (opcionales).
- **Respuesta 201:** `{ "checkout_session_id", "url" }`.
- **409:** el usuario ya tiene una suscripción activa.

### GET `/suscripciones/me`

Estado de la suscripción del usuario autenticado.

- **Respuesta 200:** objeto `Suscripcion` con `estado`
  (`activa` | `cancelada` | `vencida` | `pago_fallido`), `plan_id`, `intervalo`,
  `renovacion_automatica`, `periodo_fin` y `cancelada_en`.
- **404:** el usuario no tiene suscripción.

### POST `/suscripciones/me/cancelar`

Cancela la **renovación automática**. El usuario conserva las funciones premium hasta el
final del periodo ya pagado (`periodo_fin`).

- **Respuesta 200:** la `Suscripcion` con `renovacion_automatica: false` y `cancelada_en`
  con la marca de tiempo.
- **404:** no hay suscripción activa. **409:** ya estaba cancelada.

### POST `/suscripciones/portal`

Crea una sesión del **portal de cliente de Stripe** (Billing) para que el usuario gestione
método de pago, facturas y suscripción.

- **Cuerpo (opcional):** `return_url`.
- **Respuesta 201:** `{ "url" }` del portal.
- **404:** el usuario no tiene cliente asociado en Stripe.

### GET `/suscripciones/me/pagos`

Historial de pagos de la suscripción del usuario autenticado.

- **Query:** `limit` (1–100, por defecto 20) y `cursor` (paginación).
- **Respuesta 200:** `{ "pagos": [ Pago, ... ], "siguiente_cursor" }`.
- Cada `Pago` incluye `monto`, `moneda`, `estado`
  (`pagado` | `fallido` | `reembolsado` | `pendiente`), `fecha` y `stripe_invoice_id`.

### POST `/webhooks/stripe`

Endpoint **público sin JWT** que recibe los eventos de Stripe.

- **Autenticidad:** se verifica con la cabecera `Stripe-Signature` sobre el cuerpo crudo.
- **Idempotencia:** cada evento se procesa una sola vez (por identificador de evento de
  Stripe); Stripe puede reenviar el mismo evento.
- Según el tipo de evento, actualiza la suscripción o el pago y publica el evento de
  dominio correspondiente mediante *outbox*.
- **Respuesta 200:** `{ "recibido": true }` (también si el evento ya se había procesado).
- **400:** cuerpo inválido. **401:** firma inválida o ausente.

## Eventos de dominio publicados

Tras procesar los webhooks, ms11 publica en RabbitMQ (vhost `/critico`, con outbox):

| Evento | Cuándo | Consumidores |
|---|---|---|
| `SuscripcionActivada` | El pago del checkout se completa. | ms01, ms07, ms08, ms10 |
| `SuscripcionCancelada` | La suscripción se cancela o vence. | ms01, ms07, ms08, ms10 |
| `PagoFallido` | Un cobro recurrente falla. | ms01, ms07, ms08, ms10 |

## Autenticación

Todas las rutas `/suscripciones/*` requieren un **JWT válido emitido por ms01**, enviado en
`Authorization: Bearer <token>`. Si falta o es inválido, la respuesta es **401**. El
webhook de Stripe no usa JWT.

## Cómo visualizar el contrato

El archivo [`openapi.yaml`](./openapi.yaml) puede abrirse en cualquier visor de OpenAPI
(Swagger UI, Redoc o el editor de Swagger). El repositorio del frontend ya incluye los
recursos de Swagger UI en `FrontEnd/docs/swagger-ui`.

## Referencias

- [`../../contratos.md`](../../contratos.md) — borrador de contratos (endpoints y eventos).
- [`../../README.md`](../../README.md) — propósito, flujo de compra y principios de diseño.
- Catálogo de arquitectura, sección 2.2 (ms11) y sección 8 (ext07).
