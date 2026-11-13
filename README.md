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
| Estado | Suscripción premium con Stripe Checkout, webhook firmado y outbox (AUD-167, 13-nov) |

## Qué hace

Gestiona el **plan premium** del usuario: cobro mediante Stripe, estado de la suscripción y habilitación de las funciones premium.

- Catálogo de planes: mensual (USD 12) y anual (USD 120).
- Creación de la sesión de pago en Stripe Checkout (modo de prueba).
- Recepción de webhooks de Stripe con verificación de firma.
- Estado de la suscripción: activa, cancelada, vencida o con pago fallido.
- Publicación de eventos para habilitar o deshabilitar las funciones premium.
- Cancelación y acceso al portal de cliente de Stripe.
- Historial de pagos.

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

**Puerto `PasarelaPago`:** la lógica de planes no conoce a Stripe directamente; se puede cambiar de pasarela o simularla en pruebas.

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

## Componentes

| Archivo | Qué hace |
|---|---|
| `app/controllers/suscripciones_controller.rb` | `/suscripciones/*` con `X-Usuario-Id` de inf01. |
| `app/controllers/webhooks_controller.rb` | `/webhooks/stripe`: verifica la firma y delega en `ProcesadorWebhook`. |
| `app/services/pasarela_pago.rb` · `pasarelas/stripe.rb` · `pasarelas/normalizar.rb` | Puerto y adaptador de Stripe; traducción de los objetos de la API. |
| `app/services/procesador_webhook.rb` | Idempotencia por `evt_…` (`eventos_stripe`) en la misma transacción que los efectos. |
| `app/services/sincronizador.rb` | Aplica el estado de Stripe y deja E20–E22 en el outbox solo cuando cambia el acceso premium. |
| `app/services/publicador_outbox.rb` · `rake outbox:publicar` | Proceso `ms11-publicador` (inf04): outbox → `/critico`. |

## Variables de entorno

| Variable | Origen | Uso |
|---|---|---|
| `DATABASE_URL` | inf05 → `ms11.datos.env` | `bd_suscripciones` en db01. |
| `RABBITMQ_URL_CRITICO` | inf05 → `ms11.datos.env` | Publicador del outbox. |
| `SECRET_KEY_BASE` | Infisical `/compartidos` (`SECRET_APP`, alias de inf05) | Rails. |
| `STRIPE_SECRET_KEY`, `STRIPE_PUBLIC_KEY` | Infisical `/ms11` | API de Stripe (modo de prueba). Sin la llave secreta, checkout, cancelación y portal responden 503. |
| `STRIPE_WEBHOOK_SECRET` | Infisical `/ms11` | Firma del webhook (`whsec_…` del endpoint `https://accionesud.online/webhooks/stripe`). Sin él, el webhook responde 503. |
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
