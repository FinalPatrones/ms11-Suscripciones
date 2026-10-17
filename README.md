# ms11 — Suscripciones

Microservicio de **Acciones UD**, plataforma web de day trading del proyecto final de *Diseño Arquitectural de Software y Patrones* (Universidad Distrital).

| Campo | Valor |
|---|---|
| ID | ms11 |
| Dominio | Cuenta |
| Lenguaje / framework | Ruby · Ruby on Rails (modo API) |
| Almacenamiento | db01 PostgreSQL (`bd_suscripciones`) |
| Externos | ext07 Stripe (modo de prueba) |
| Contratos | [contratos.md](contratos.md) (borrador) |
| Estado | Esqueleto del framework inicializado; sin lógica de negocio |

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
- Gema oficial `stripe`; la gema `pay` de Rails resuelve suscripciones y webhooks con poco código propio.
- Cliente de RabbitMQ (por ejemplo `bunny`) para publicar en inf02, vhost `/critico`.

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
