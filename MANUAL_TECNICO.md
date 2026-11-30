# Manual técnico — ms11 · Suscripciones

## 1. Descripción general

ms11 administra las suscripciones premium y la integración de pagos de Acciones UD con Stripe. Ofrece catálogo de planes, sesiones Checkout, cancelación de renovación, portal de facturación, historial de pagos y consulta administrativa. También procesa depósitos y devoluciones para el servicio de fondos ms06.

Stripe gestiona el cobro; ms11 conserva su representación local y publica cambios de suscripción. ms06 mantiene el libro contable y acredita o revierte fondos. El retorno del navegador desde Checkout no confirma un pago: la confirmación procede del webhook firmado.

| Plan | Identificador | Precio |
|---|---|---|
| Premium mensual | `plan_mensual` | USD 12 por mes |
| Premium anual | `plan_anual` | USD 120 por año |

Fuente del catálogo: [planes.rb](app/services/planes.rb).

## 2. Tecnologías y arquitectura interna

| Elemento | Implementación |
|---|---|
| Runtime | Ruby 3.4.11 |
| API | Rails 8.1, modo API; Puma |
| Persistencia | PostgreSQL, Active Record y migraciones |
| Pagos | SDK Stripe, dependencia `~> 21.0` |
| Mensajería | RabbitMQ mediante Bunny, dependencia `~> 3.6` |
| Contenedor | Ruby slim, ejecución con usuario sin privilegios |
| Calidad | Minitest/Rails, SimpleCov, RuboCop, Brakeman y Bundler Audit |

Las restricciones de dependencias se encuentran en [Gemfile](Gemfile); las versiones resueltas, en [Gemfile.lock](Gemfile.lock).

| Directorio | Responsabilidad |
|---|---|
| [app/controllers](app/controllers) | API, autenticación delegada, administración y webhook |
| [app/models](app/models) | Suscripciones, pagos, depósitos, reembolsos y eventos |
| [app/services](app/services) | Reglas, sincronización, pasarela y cliente de ms06 |
| [config](config) | Rutas, base de datos y ambientes |
| [db](db) | Esquema y migraciones |
| [lib/tasks](lib/tasks) | Proceso publicador del outbox |
| [test](test) | Pruebas y dobles de integraciones |
| [docs/endpoints](docs/endpoints) | Contrato OpenAPI |

Separa controladores, modelos y servicios de aplicación. `PasarelaPago` actúa como puerto sustituible; el adaptador `Pasarelas::Stripe` encapsula el SDK y `Pasarelas::Normalizar` traduce objetos externos. El outbox transaccional desacopla los cambios persistidos de su publicación.

```mermaid
flowchart LR
  G[inf01 · acceso autenticado] --> API[API Rails ms11]
  API --> S[Stripe Checkout y portal]
  S --> W[Webhook firmado]
  W --> DB[(PostgreSQL)]
  W --> F[ms06 · fondos]
  DB --> P[Publicador outbox]
  P --> R[RabbitMQ · /critico]
```

## 3. Configuración e instalación

Requiere Ruby 3.4.11, Bundler, PostgreSQL y bibliotecas de compilación para la gema `pg`. RabbitMQ es necesario para publicar eventos y Stripe para operaciones de pago. Node.js/npm se utiliza para la colección Newman; Make, para los comandos agrupados.

| Variable | Uso / valor predeterminado |
|---|---|
| `DATABASE_URL` | Conexión PostgreSQL; requerida en producción |
| `RAILS_ENV` | Ambiente de Rails |
| `SECRET_KEY_BASE` | Secreto de aplicación en producción; suministrarlo externamente |
| `STRIPE_SECRET_KEY` | Autenticación de servidor con Stripe |
| `STRIPE_WEBHOOK_SECRET` | Validación de firma del webhook |
| `APP_URL` | Origen permitido para retornos de Checkout y portal |
| `DOMINIO_PUBLICO` | Construye `APP_URL` si esta no se define; dominio predeterminado `accionesud.online` |
| `MS06_URL` | Base de fondos; `http://ms06:8080` |
| `RABBITMQ_URL_CRITICO` | Conexión al vhost `/critico` |
| `RAILS_MAX_THREADS` | Conexiones/hilos; valor predeterminado 5 en la configuración de base de datos |
| `RAILS_LOG_LEVEL` | Nivel de log en producción; `info` |
| `RAILS_ASSUME_SSL`, `RAILS_FORCE_SSL` | `true` en producción; terminación TLS delegada al proxy |
| `RAILS_DB_PREPARE` | `true` en el entrypoint; controla preparación automática de base de datos |

En desarrollo y pruebas se usan, respectivamente, `ms11_suscripciones_development` y `ms11_suscripciones_test`, salvo configuración mediante URL. Mantener las bases de pruebas separadas de producción.

Ejecución desde la raíz, con las variables de conexión y secretos suministradas al proceso:

```bash
bundle install
ruby bin/rails db:prepare
ruby bin/rails server -b 0.0.0.0 -p 8111
```

Ejecutar el publicador en otro proceso con el mismo ambiente:

```bash
bundle exec rake outbox:publicar
```

El servidor Rails utiliza 3000 por defecto; el ejemplo local publica 8111. PostgreSQL y AMQP utilizan los puertos especificados en sus URL.

El [Dockerfile](Dockerfile) construye dependencias y caché Bootsnap en varias etapas, expone 3000 y ejecuta Rails con UID/GID 1000. El [entrypoint](bin/docker-entrypoint) aplica `db:prepare` al comando de servidor salvo desactivación explícita.

```bash
docker build -t acciones-ud-ms11 .
docker run --rm --name ms11 --network acciones-backend --env-file /ruta/segura/ms11.env -p 8111:3000 acciones-ud-ms11
docker run --rm --name ms11-publicador --network acciones-backend --env-file /ruta/segura/ms11.env acciones-ud-ms11 bundle exec rake outbox:publicar
```

La red y el archivo de ambiente del ejemplo deben existir; las URL deben resolver desde los contenedores. El exchange `acciones.eventos` debe estar aprovisionado. Para acceso HTTP directo de diagnóstico en producción, ajustar deliberadamente las variables SSL al entorno de prueba.

## 4. Funcionamiento y persistencia

### Suscripciones

1. El usuario selecciona un plan válido. Se rechaza un Checkout si ya tiene una suscripción vigente.
2. Stripe crea la sesión y recibe al usuario en su interfaz de pago.
3. El webhook vincula cliente, usuario y suscripción; los eventos de suscripción y factura actualizan la base local.
4. Una activación, renovación o cancelación produce su evento de dominio dentro de la misma transacción.
5. Cancelar programa el fin de renovación; el período pagado conserva su vigencia hasta su terminación.

La sincronización traduce estados de Stripe a `activa`, `pago_fallido`, `cancelada`, `vencida` o `pendiente`; descarta actualizaciones anteriores a la última aplicada. Los pagos se identifican por factura Stripe. El historial usa paginación por cursor, orden descendente de fecha e identificador y límites entre 1 y 100.

### Depósitos y reembolsos

ms06 solicita un depósito con UUID de usuario y monto positivo de hasta dos decimales, limitado a USD 999.999.999,99. ms11 conserva el depósito pendiente y genera Checkout de pago único. Al confirmarse el pago, solicita a ms06 su acreditación. Un rechazo contable 409/422 provoca devolución; un fallo de disponibilidad provoca respuesta 503 y permite reentrega del webhook.

Un intento de pago rechazado registra el motivo y permite continuar en la sesión. Los eventos de pago asíncrono fallido o sesión vencida cierran el depósito. Reembolsos externos y disputas originan reversos en ms06. El servicio de reembolsos distribuye el monto entre depósitos elegibles y usa claves de idempotencia en Stripe; su resultado puede ser inferior al monto solicitado.

| Entidad | Datos y finalidad |
|---|---|
| `Suscripcion` | Usuario, plan, estado, período e identificadores Stripe |
| `Pago` | Factura, importe, estado, intento y próximo intento |
| `Deposito` | Checkout, intención de pago, importe y acumulados de devoluciones/disputas |
| `Reembolso` | Seguimiento local del reembolso y referencia Stripe |
| `EventoStripe` | Identificador externo único para deduplicar webhooks |
| `EventoOutbox` | Sobre del evento y fecha de publicación |

Esquema y restricciones: [schema.rb](db/schema.rb). Los importes se procesan con decimales. La deduplicación del webhook y sus cambios locales comparten transacción; las llamadas a servicios externos dependen además de sus claves y referencias idempotentes.

## 5. Comunicación e integraciones

Las siguientes rutas son internas al servidor. inf01 publica las rutas de suscripción bajo `/api/suscripciones`; las rutas `/interno` corresponden exclusivamente a la red backend.

| Método | Ruta | Operación |
|---|---|---|
| GET | `/suscripciones/planes` | Catálogo |
| POST | `/suscripciones/checkout` | Checkout; `plan_id`, retornos opcionales |
| GET | `/suscripciones/me` | Suscripción propia |
| POST | `/suscripciones/me/cancelar` | Cancelar renovación |
| POST | `/suscripciones/portal` | Portal Stripe; retorno opcional |
| GET | `/suscripciones/me/pagos` | Historial; `limit`, `cursor` |
| GET | `/suscripciones/admin/estado` | Pasarela, conteos y último evento; administrador |
| POST | `/webhooks/stripe` | Evento firmado por Stripe |
| POST | `/interno/pagos/depositos` | Crear depósito |
| GET | `/interno/pagos/depositos/:id` | Consultar depósito por usuario |
| POST | `/interno/pagos/depositos/:id/devolucion` | Devolución de depósito |
| POST | `/interno/pagos/reembolsos` | Reembolsar por usuario, movimiento y monto |
| GET | `/interno/pagos/reembolsable` | Monto disponible para devolución |
| GET | `/up` | Salud de Rails |
| GET | `/docs`, `/docs/openapi.json` | Interfaz y especificación |

Referencia: [routes.rb](config/routes.rb) y [OpenAPI](docs/endpoints/openapi.yaml).

| Integración | Contrato |
|---|---|
| Stripe | Checkout de suscripción/pago, portal, cancelación y reembolsos |
| ms06 | `POST /interno/fondos/depositos` y `POST /interno/fondos/reversos`; conexión y lectura con timeout de 5 s |
| RabbitMQ | Publica `SuscripcionActivada`, `SuscripcionCancelada`, `PagoFallido`; exchange topic `acciones.eventos`, vhost `/critico`, routing key igual al tipo |
| Consumidores premium | ms01 y ms07 reciben cambios de vigencia según los contratos del sistema |

Consume webhooks `checkout.session.*` implementados, `payment_intent.payment_failed`, `customer.subscription.*` implementados, `invoice.paid`, `invoice.payment_failed`, `charge.refunded`, `charge.dispute.created`, `refund.updated`, `refund.failed` y `charge.refund.updated`. La lista exacta se concentra en [procesador_webhook.rb](app/services/procesador_webhook.rb). El servicio no contiene un consumidor RabbitMQ: su entrada de pagos es HTTP.

## 6. Seguridad y tolerancia a fallos

- inf01 valida JWT con ms01 y sustituye `X-Usuario-Id`; ms11 valida el UUID y limita las consultas al usuario. La administración exige `ADMINISTRADOR` en `X-Usuario-Roles`. Estos encabezados requieren acceso restringido al backend.
- El webhook valida cuerpo original y `Stripe-Signature` con el secreto configurado. Eventos duplicados o no utilizados reciben confirmación sin repetir efectos.
- Las URL de retorno deben compartir esquema, host y puerto con `APP_URL`, lo que evita redirecciones abiertas.
- Stripe aloja la captura del instrumento de pago. Los filtros de Rails ocultan parámetros sensibles, incluidos secretos, tokens y códigos de verificación de tarjeta.
- Producción desactiva detalles de errores, asume proxy TLS y fuerza SSL por defecto. El contenedor usa un usuario sin privilegios.
- Outbox usa bloqueos `FOR UPDATE SKIP LOCKED`, lotes de 50, mensajes persistentes y confirmación del broker antes de marcar publicación. Reconecta tras 5 s; entrega al menos una vez, con deduplicación requerida en consumidores.

| Estado | Situación |
|---|---|
| 400 | Plan, URL, cursor, límite, UUID, monto o evento inválido |
| 401 / 403 | Identidad ausente, firma inválida o rol insuficiente |
| 404 / 409 | Recurso propio ausente o conflicto de negocio |
| 502 | Error de comunicación con la pasarela |
| 503 | Pasarela sin configurar o ms06 no disponible |

La respuesta de error de aplicación utiliza `codigo` y `mensaje`. La indisponibilidad de RabbitMQ conserva eventos en PostgreSQL; no invalida el cambio de dominio confirmado.

## 7. Pruebas, operación y mantenimiento

Con dependencias de desarrollo instaladas:

```bash
make calidad
make lint
make auditoria
make pruebas
make integracion MS11_URL=http://localhost:8111
```

[Makefile](Makefile) agrupa RuboCop, Brakeman, Bundler Audit y preparación/ejecución de pruebas Rails. La colección de integración requiere servidor disponible y Node.js/npm. Las pruebas en [test](test) cubren controladores, sincronización, webhooks, depósitos, reembolsos, pasarela y publicador mediante dobles de servicios externos.

En producción, los logs salen por stdout con hora UTC y request ID; el webhook registra identificador, tipo y resultado. Supervisar servidor y publicador por separado, el último evento Stripe, antigüedad del outbox pendiente y respuestas 5xx. `/up` no sustituye la comprobación funcional de Stripe, ms06 y RabbitMQ.

| Síntoma | Comprobación operativa |
|---|---|
| Checkout devuelve 503 | Presencia y validez de configuración Stripe en el proceso |
| Webhook devuelve 401 | Secreto del endpoint y conservación del cuerpo original por el proxy |
| Depósito no acreditado, webhook 503 | URL, red y logs de ms06; comprobar reentrega del evento |
| Premium no se propaga | Publicador activo, exchange/vhost y filas de outbox sin publicar |
| Redirección HTTPS inesperada | Configuración SSL y encabezados del proxy |
| Error al iniciar contenedor | Disponibilidad de PostgreSQL y resultado de `db:prepare` |

Aplicar migraciones con `ruby bin/rails db:prepare`, respaldar PostgreSQL antes de cambios de esquema y conservar la correlación entre referencias Stripe, filas locales y movimientos de ms06. No eliminar eventos de deduplicación ni editar importes para resolver inconsistencias sin una conciliación previa.
