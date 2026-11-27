# ms11 — Suscripciones

Microservicio de **Acciones UD**, plataforma web de day trading del proyecto final de *Diseño Arquitectural de Software y Patrones* (Universidad Distrital).

| Campo | Valor |
|---|---|
| ID | ms11 |
| Dominio | Cuenta |
| Lenguaje / framework | Ruby · Ruby on Rails (modo API) |
| Almacenamiento | db01 PostgreSQL (`bd_suscripciones`) |
| Externos | ext07 Stripe (modo de prueba) |
| Contratos | [contratos.md](contratos.md) · OpenAPI en `/docs/` |
| Estado | Suscripción premium con Stripe Checkout, webhook firmado y outbox (AUD-167, 13-nov). Depósitos de fondos con Stripe y reembolsos de los retiros para ms06 (25-nov) |

## Qué hace

Gestiona el **plan premium** del usuario: cobro mediante Stripe, estado de la suscripción y habilitación de las funciones premium.

- Catálogo de planes: mensual (USD 12) y anual (USD 120).
- Creación de la sesión de pago en Stripe Checkout (modo de prueba).
- Recepción de webhooks de Stripe con verificación de firma.
- Estado de la suscripción: activa, cancelada, vencida o con pago fallido.
- Publicación de eventos para habilitar o deshabilitar las funciones premium.
- Cancelación y acceso al portal de cliente de Stripe.
- Historial de pagos.
- **Depósitos y retiros de fondos (25-nov):** el pago con tarjeta de los depósitos (Checkout `mode=payment`) y el reembolso a la tarjeta de los retiros, para ms06 (libro contable) por `/interno/pagos`.

## Para qué lo hace

Las funciones premium (watchlist, alertas, entre otras) son una fuente de ingresos de la plataforma, y el cobro recurrente tiene muchos casos borde: pagos fallidos, renovaciones, cancelaciones, reintentos de Stripe. ms11 aísla toda esa lógica y la integración con la pasarela; los demás servicios solo se enteran de si el usuario es premium o no mediante eventos.

## Cómo lo hace

**Stack previsto**

- **Ruby on Rails** en modo `--api` sobre PostgreSQL.
- Gema oficial `stripe` (21, API `2026-10-28.endive`). No se usó `pay`: son pocos eventos y el puerto `PasarelaPago` deja a Stripe en un solo adaptador.
- `bunny` publica el outbox en inf02, vhost `/critico`, con publisher confirms.

**Flujo de compra**

1. `POST /suscripciones/checkout` crea la sesión en Stripe Checkout y devuelve la URL de pago.
2. El usuario paga en la página de Stripe.
3. Stripe llama a `POST /webhooks/stripe`; ms11 **verifica la firma** (la ruta no usa JWT).
4. Si el evento no se había procesado (idempotencia por identificador de evento de Stripe), se actualiza la suscripción y se publica `SuscripcionActivada` con outbox.
5. ms01 marca al usuario como premium en el token y ms07 habilita sus alertas.

**Puerto `PasarelaPago` (patrón Adapter):** la lógica de planes no conoce a Stripe directamente; se puede cambiar de pasarela o simularla en pruebas. El puerto es el *Target* y `Pasarelas::Stripe` el *Adapter* sobre la gema `stripe` (*Adaptee*); los controladores son el *Client* y solo hablan con el puerto.

**Fuente de verdad externa:** Stripe determina el estado del pago; ms11 refleja ese estado.

**Datos**

| Almacén | Contenido |
|---|---|
| db01 · `bd_suscripciones` | suscripciones, pagos, eventos de Stripe procesados, outbox |

**Eventos**

- Publica: `SuscripcionActivada`, `SuscripcionCancelada`, `PagoFallido`.

**Principios de diseño**

| Principio | Qué facilita |
|---|---|
| Puerto/adaptador (`PasarelaPago`) | Cambiar o simular la pasarela sin tocar los planes. |
| Idempotencia en webhooks | Stripe reenvía eventos; cada uno se procesa una vez. |
| Autenticidad por firma | Solo se aceptan webhooks firmados por Stripe. |
| Fuente de verdad externa | Stripe manda sobre el estado del pago. |

**Patrón Adapter (puerto/adaptador, hexagonal)**

La integración con la pasarela aplica el patrón *Adapter* para aislar a Stripe del dominio de suscripciones. Es el mismo patrón transversal que ms03, ms05 y ms08 usan para sus proveedores externos (ver `patrones-diseno-propuestas.md`).

| Rol del patrón | Componente | Archivo |
|---|---|---|
| **Target** (puerto) | `PasarelaPago`: contrato que ms11 necesita (`crear_checkout`, `crear_portal`, `cancelar_al_final`, `verificar_evento`, `estado`) y excepciones propias (`FirmaInvalida`, `EventoInvalido`, `NoDisponible`, `SinConfigurar`). | `app/services/pasarela_pago.rb` |
| **Adapter** | `Pasarelas::Stripe`: implementa el puerto sobre la gema `stripe` y traduce sus errores a las excepciones del puerto. | `app/services/pasarelas/stripe.rb` |
| **Adaptee** | Gema `stripe` (`::Stripe::Checkout::Session`, `::Stripe::Subscription`, `::Stripe::Webhook`, `::Stripe::Balance`). | — |
| **Client** | `SuscripcionesController`, `WebhooksController`, `AdministracionController`: solo usan `PasarelaPago.actual`, nunca `::Stripe` directo. | `app/controllers/*` |
| **Traductor (ACL)** | `Pasarelas::Normalizar`: mapea el JSON de Stripe (suscripción, factura, sesión de checkout) al modelo interno. | `app/services/pasarelas/normalizar.rb` |

El `attr_writer :actual` del puerto permite inyectar `PasarelaFalsa` (`test/support/pasarela_falsa.rb`) en las pruebas sin llamar a Stripe. Cumple inversión de dependencias (SOLID-D) y abierto/cerrado: una pasarela nueva sería otro adaptador, sin tocar planes ni controladores. No se usa Strategy ni una segunda pasarela porque solo existe Stripe; añadirlas sin un proveedor real sería sobrediseño.

## Depósitos y retiros de fondos (25-nov)

ms06 sigue siendo el único que mueve saldo; ms11 solo habla con Stripe. Se comunican por HTTP en la red backend (`/interno/*`, que inf01 no publica), sin colas nuevas: Stripe hace de reintento (si ms06 no responde, el webhook contesta 503 y Stripe lo reenvía hasta por 3 días) y ms06 es idempotente por la referencia `STRIPE:<depositoId>`.

**Depósito**

1. ms06 (`POST /fondos/depositos/checkout`) valida la cuenta y los límites del custodio y llama a `POST /interno/pagos/depositos`; ms11 crea el depósito `pendiente` y la sesión de Checkout (vence en 30 min) con regreso a `/app/fondos/deposito/exito|cancelado?deposito=<id>`.
2. Stripe confirma (`checkout.session.completed` pagado o `checkout.session.async_payment_succeeded`) → depósito `pagado` y `POST /interno/fondos/depositos` en ms06. Si ms06 no lo acepta (409 `LIMITE_*`: otra sesión del mismo día ya se acreditó), ms11 devuelve el pago completo y lo deja `rechazado`.
3. `payment_intent.payment_failed` guarda el motivo (`insufficient_funds`, `card_declined`…) para la pantalla de regreso; el depósito sigue `pendiente` porque el usuario puede reintentar en la misma sesión. `checkout.session.expired` y `checkout.session.async_payment_failed` lo cierran (`vencido`, `fallido`).
4. `charge.refunded` por encima de lo que pidió ms11 (reembolso desde el Dashboard) y `charge.dispute.created` (contracargo) → `POST /interno/fondos/reversos` en ms06 (`REVERSO_DEPOSITO`).

**Retiro**

ms06 llama a `POST /interno/pagos/reembolsos` dentro del retiro (cuenta bloqueada). ms11 reparte el monto entre los depósitos con saldo por devolver, del más nuevo al más viejo, con un `Refund` por cada uno (clave `retiro:<movimiento>:<deposito>`); lo que no cabe (saldo anterior a Stripe, ganancias) lo envía ms06 por el custodio. Si Stripe rechaza el primer reembolso responde 409 y ms06 no hace el retiro. La fila del reembolso y lo reservado se guardan **antes** de llamar a Stripe, para que el `charge.refunded` de ese reembolso no se tome como externo. Un reembolso que falla después (`refund.updated`/`refund.failed`) se revierte en ms06 (`REVERSO_RETIRO`).

**En el Dashboard de Stripe** el endpoint del webhook debe estar suscrito también a: `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`, `checkout.session.expired`, `payment_intent.payment_failed`, `charge.refunded`, `charge.dispute.created`, `refund.updated` y `refund.failed`.

## Componentes

| Archivo | Qué hace |
|---|---|
| `app/controllers/suscripciones_controller.rb` | `/suscripciones/*` con `X-Usuario-Id` de inf01. |
| `app/controllers/webhooks_controller.rb` | `/webhooks/stripe`: verifica la firma y delega en `ProcesadorWebhook`. |
| `app/services/pasarela_pago.rb` · `pasarelas/stripe.rb` · `pasarelas/normalizar.rb` | Puerto y adaptador de Stripe; traducción de los objetos de la API. |
| `app/services/procesador_webhook.rb` | Idempotencia por `evt_…` (`eventos_stripe`) en la misma transacción que los efectos. |
| `app/services/sincronizador.rb` | Aplica el estado de Stripe y deja E20–E22 en el outbox solo cuando cambia el acceso premium. |
| `app/services/publicador_outbox.rb` · `rake outbox:publicar` | Proceso `ms11-publicador` (inf04): outbox → `/critico`. |
| `app/controllers/interno/pagos_controller.rb` | `/interno/pagos/*` para ms06: crear y consultar depósitos, devolverlos, reembolsar retiros y lo reembolsable. |
| `app/services/depositos.rb` · `reembolsos.rb` | Depósitos de Stripe (acreditar, fallos, reembolsos externos, contracargos) y reembolsos de los retiros. |
| `app/services/ms06_fondos.rb` | Cliente HTTP de ms06 (`MS06_URL`): acreditar y revertir. |

## Variables de entorno

| Variable | Origen | Uso |
|---|---|---|
| `DATABASE_URL` | inf05 → `ms11.datos.env` | `bd_suscripciones` en db01. |
| `RABBITMQ_URL_CRITICO` | inf05 → `ms11.datos.env` | Publicador del outbox. |
| `SECRET_KEY_BASE` | Infisical `/compartidos` (`SECRET_APP`, alias de inf05) | Rails. |
| `STRIPE_SECRET_KEY`, `STRIPE_PUBLIC_KEY` | Infisical `/ms11` | API de Stripe (modo de prueba). Sin la llave secreta, checkout, cancelación y portal responden 503. |
| `STRIPE_WEBHOOK_SECRET` | Infisical `/ms11` | Firma del webhook (`whsec_…` del endpoint `https://accionesud.online/webhooks/stripe`). Sin él, el webhook responde 503. |
| `MS06_URL` | opcional | ms06 en la red backend (por defecto `http://ms06:8080`). |
| `APP_URL` | opcional | Origen permitido para `success_url`, `cancel_url` y `return_url` (por defecto `https://accionesud.online`). |

## Calidad y pruebas

```bash
make calidad       # RuboCop + Brakeman + bundler-audit + pruebas (cobertura >= 80 %, SimpleCov)
make integracion   # colección Postman contra MS11_URL (por defecto http://localhost:8111)
```

**Prueba con Stripe (modo de prueba):** `POST /api/suscripciones/checkout` con `{"plan_id":"plan_mensual"}`, abrir la `url` y pagar con la tarjeta `4242 4242 4242 4242` (fecha futura, cualquier CVC). Stripe llama al webhook; `GET /api/suscripciones/me` queda `activa` y el siguiente token de ms01 trae `premium: true`. Con Stripe CLI se pueden reenviar eventos: `stripe events resend evt_…`.

## Ejecución local

Esqueleto generado con `rails new --api --database=postgresql` (Rails 8.1.4, Ruby 3.4).

```bash
bundle install
bin/rails db:prepare   # requiere PostgreSQL configurado en config/database.yml
bin/rails test         # pruebas
bin/rails server       # levanta el servicio en http://localhost:3000
```

## Referencias

- Catálogo de arquitectura, sección 2.2 y sección 8 (ext07).
- [contratos.md](contratos.md)

## Licencia

Software propietario. © 2026 Daniel Mateo Ballesteros Molina, Carlos Alberto Barriga Gamez, Laura Culma y Alejandro Nuñez. Todos los derechos reservados.

No se permite usar, copiar, modificar, distribuir ni desplegar este código sin autorización escrita de los titulares. El docente y los evaluadores de la Universidad Distrital pueden consultarlo y ejecutarlo para revisarlo y calificarlo. Las dependencias de terceros conservan sus propias licencias. Las condiciones completas están en [`LICENSE`](LICENSE).
