# Contratos — ms11 Suscripciones

> **Estado: borrador.** Solo se enuncian los endpoints y eventos que debe tener el servicio. Los esquemas de petición y respuesta, los códigos de error y el versionado se definirán durante el desarrollo.

**Convenciones de rutas**

- Las rutas públicas se exponen como `/api/<ruta>` a través de inf01 (Nginx) y requieren el JWT emitido por ms01.
- `/webhooks/*` es pública, sin JWT, y se valida con la firma del proveedor.

## Endpoints REST

| Método | Ruta | Acceso | Descripción |
|---|---|---|---|
| GET | `/suscripciones/planes` | JWT | Planes disponibles. |
| POST | `/suscripciones/checkout` | JWT | Crea la sesión de pago y devuelve la URL. |
| GET | `/suscripciones/me` | JWT | Estado actual de la suscripción. |
| POST | `/suscripciones/me/cancelar` | JWT | Cancela la renovación. |
| POST | `/suscripciones/portal` | JWT | URL del portal de cliente de Stripe. |
| GET | `/suscripciones/me/pagos` | JWT | Historial de pagos. |
| POST | `/webhooks/stripe` | Webhook (firma Stripe) | Eventos de Stripe. |

## Eventos publicados (RabbitMQ, con outbox)

| Evento | Canal | Consumidores |
|---|---|---|
| `SuscripcionActivada` | `/critico` → `/soporte` | ms01, ms07, ms08, ms10 |
| `SuscripcionCancelada` | `/critico` → `/soporte` | ms01, ms07, ms08, ms10 |
| `PagoFallido` | `/critico` → `/soporte` | ms01, ms07, ms08, ms10 |

## Eventos consumidos

Ninguno de RabbitMQ. Recibe los eventos de Stripe por webhook.

## Integraciones externas

| ID | API | Uso |
|---|---|---|
| ext07 | Stripe (modo de prueba) | Checkout, Billing (suscripciones), portal de cliente y webhooks. |
