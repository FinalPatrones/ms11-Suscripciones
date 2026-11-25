# Contratos — ms11 Suscripciones

> **Estado: implementado (13-nov, AUD-167).** Esquemas completos en [`docs/endpoints/openapi.yaml`](docs/endpoints/openapi.yaml), servidos en `GET /docs/openapi.json` y `GET /docs/` (por la IP: `/ms11/docs/`).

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
| GET | `/suscripciones/admin/estado` | JWT · administrador | **14-nov:** estado de Stripe (`OPERATIVO`, `CAIDO`, `NO_CONFIGURADO`; modo, latencia, webhook configurado) y suscripciones por estado; 403 si no es ADMINISTRADOR. |
| GET | `/suscripciones/me/pagos` | JWT | Historial de pagos. |
| POST | `/webhooks/stripe` | Webhook (firma Stripe) | Eventos de Stripe. |
| POST | `/interno/pagos/depositos` | Interno (ms06) | **25-nov:** crea el depósito y su sesión de Stripe Checkout; `{deposito_id, url}`. |
| GET | `/interno/pagos/depositos/{id}?usuario_id=` | Interno (ms06) | Estado del depósito: `pendiente`, `pagado`, `fallido`, `vencido` o `rechazado`, con `motivo_fallo`. |
| POST | `/interno/pagos/depositos/{id}/devolucion` | Interno (ms06) | El custodio rechazó el depósito: el pago vuelve a la tarjeta (idempotente). |
| POST | `/interno/pagos/reembolsos` | Interno (ms06) | Devuelve a la tarjeta un retiro, repartido entre los depósitos; `{reembolsado}` (409 `reembolso_rechazado`). |
| GET | `/interno/pagos/reembolsable?usuario_id=` | Interno (ms06) | Lo que aún se puede devolver a la tarjeta. |

## Eventos publicados (RabbitMQ, con outbox)

| Evento | Canal | Consumidores |
|---|---|---|
| `SuscripcionActivada` (E20) | `/critico` → `/soporte` | ms01, ms07, ms08, ms09, ms10 |
| `SuscripcionCancelada` (E21) | `/critico` → `/soporte` | ms01, ms07, ms08, ms09, ms10 |
| `PagoFallido` (E22) | `/critico` → `/soporte` | ms08, ms09, ms10 |

Sobre común y campos en `ProyectoFinal/docs/arquitectura/contratos-eventos.md` (§1.2 y E20–E22). Cuándo se publica cada uno:

| Evento | Cuándo | Campos propios |
|---|---|---|
| `SuscripcionActivada` | Stripe pone la suscripción `active` (primer pago), renueva el periodo o se revierte una cancelación programada. | `usuarioId`, `suscripcionId`, `plan` (`MENSUAL`·`ANUAL`), `periodoFin` |
| `SuscripcionCancelada` | Se programa la cancelación al final del periodo (`cancelarAlFinal: true`, sigue premium hasta `periodoFin`) o la suscripción termina (`cancelarAlFinal: false`, `periodoFin` = fin real). | los de arriba + `cancelarAlFinal`, `motivo` (`cancellation_details.reason` de Stripe) |
| `PagoFallido` | Cada intento de cobro fallido (`invoice.payment_failed`). | `usuarioId`, `suscripcionId`, `pagoId`, `monto` (string), `moneda`, `intento`, `proximoIntento` |

Un evento de Stripe repetido no vuelve a publicar nada (idempotencia por `evt_…`), y uno que llega después de otro más nuevo se descarta.

## Eventos consumidos

Ninguno de RabbitMQ. Recibe los eventos de Stripe por webhook.

## Integraciones externas

| ID | API | Uso |
|---|---|---|
| ext07 | Stripe (modo de prueba, API `2026-10-28.endive` de la gema `stripe` 21) | Checkout, Billing (suscripciones), portal de cliente y webhooks. |

Eventos de Stripe que procesa `/webhooks/stripe`: `checkout.session.completed`, `customer.subscription.created|updated|deleted|paused|resumed`, `invoice.paid`, `invoice.payment_failed` y, para los depósitos (25-nov), `checkout.session.async_payment_succeeded|async_payment_failed|expired`, `payment_intent.payment_failed`, `charge.refunded`, `charge.dispute.created`, `refund.updated`, `refund.failed` y `charge.refund.updated`. Los demás se anotan y se ignoran.

## Llamadas a otros servicios

| Servicio | Endpoint | Uso |
|---|---|---|
| ms06 | `POST /interno/fondos/depositos` | Acreditar un depósito pagado (idempotente; 409 `LIMITE_*` → ms11 devuelve el pago). |
| ms06 | `POST /interno/fondos/reversos` | Revertir un depósito (reembolso externo, contracargo) o un retiro (reembolso fallido). |
