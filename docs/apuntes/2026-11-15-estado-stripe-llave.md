# 15-nov · "Stripe rechazó la llave" con una llave válida

## Síntoma

La pantalla de integraciones de la administración (UI-ADM-08, `GET /api/suscripciones/admin/estado`) mostraba Stripe como **CAIDO**, con el detalle "Stripe rechazó la llave". Checkout, portal y cancelación funcionaban.

## Verificación de la llave

- `STRIPE_SECRET_KEY` en `acciones-ud-ms11` (VM de Azure): prefijo `sk_test_`, 107 caracteres y la misma huella SHA-256 que la llave del `.env` local (solo se compararon los primeros 12 caracteres del hash).
- Desde el contenedor, `Stripe::Balance.retrieve({}, { api_key: ENV["STRIPE_SECRET_KEY"] })` responde con `livemode=false`. La llave es válida.

## Causa

En la gema `stripe` 21.0.0 la firma es `Balance.retrieve(params = {}, opts = {})`. `Pasarelas::Stripe#estado` llamaba a `retrieve(opciones)`, así que `{ api_key: … }` llegaba como `params`: la llave se enviaba como parámetro de la consulta y no como credencial. Stripe respondía `AuthenticationError`, que el método traduce a "Stripe rechazó la llave".

La prueba no lo detectó porque reemplazaba `retrieve` por un lambda de un solo argumento y daba por buena la llamada equivocada.

## Corrección

- `Balance.retrieve({}, opciones)`.
- En la prueba, el reemplazo imita la firma real y exige `params = {}` y la llave en `opts`.
- Una prueba nueva verifica `Stripe::Balance.method(:retrieve).parameters == [[:opt, :params], [:opt, :opts]]`: si la gema cambia la firma, la prueba falla en vez de seguir imitando una firma vieja.

## Cómo se verificó

En contenedores temporales (`ruby:3.4.11` + `postgres:17`): `ruby -wc`, RuboCop (56 archivos, sin ofensas), Brakeman (sin avisos), bundler-audit (sin vulnerabilidades) y 49 pruebas sin fallos. Cobertura: 97,35 % de líneas y 87,32 % de ramas.
