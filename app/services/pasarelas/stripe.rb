module Pasarelas
  # Adaptador de PasarelaPago para Stripe (ext07, modo de prueba).
  class Stripe
    TOLERANCIA_FIRMA = 300 # segundos (la de Stripe por defecto)

    def initialize(clave:, secreto_webhook:)
      @clave = clave
      @secreto_webhook = secreto_webhook
    end

    def crear_checkout(usuario_id:, plan:, cliente_id:, exito_url:, cancelar_url:)
      metadata = { usuario_id: usuario_id, plan: plan.codigo }
      parametros = {
        mode: "subscription",
        client_reference_id: usuario_id,
        line_items: [ { quantity: 1, price_data: {
          currency: plan.moneda.downcase, unit_amount: plan.centavos,
          recurring: { interval: plan.intervalo_stripe }, product_data: { name: "Acciones UD · #{plan.nombre}" }
        } } ],
        metadata: metadata,
        subscription_data: { metadata: metadata },
        success_url: exito_url,
        cancel_url: cancelar_url
      }
      parametros[:customer] = cliente_id if cliente_id.present?
      sesion = llamar { ::Stripe::Checkout::Session.create(parametros, opciones) }
      { id: sesion.id, url: sesion.url }
    end

    def crear_portal(cliente_id:, retorno_url:)
      llamar { ::Stripe::BillingPortal::Session.create({ customer: cliente_id, return_url: retorno_url }, opciones) }.url
    end

    def cancelar_al_final(suscripcion_externa_id)
      sub = llamar { ::Stripe::Subscription.update(suscripcion_externa_id, { cancel_at_period_end: true }, opciones) }
      Normalizar.suscripcion(JSON.parse(sub.to_json))
    end

    def verificar_evento(cuerpo, firma)
      raise PasarelaPago::SinConfigurar, "falta STRIPE_WEBHOOK_SECRET" if @secreto_webhook.blank?

      ::Stripe::Webhook::Signature.verify_header(cuerpo, firma.to_s, @secreto_webhook, tolerance: TOLERANCIA_FIRMA)
      datos = JSON.parse(cuerpo)
      raise PasarelaPago::EventoInvalido, "evento sin id o tipo" unless datos.is_a?(Hash) && datos["id"] && datos["type"]

      { id: datos["id"], tipo: datos["type"], creado_en: Normalizar.hora(datos["created"]) || Time.current,
        objeto: datos.dig("data", "object") || {} }
    rescue ::Stripe::SignatureVerificationError => e
      raise PasarelaPago::FirmaInvalida, e.message
    rescue JSON::ParserError => e
      raise PasarelaPago::EventoInvalido, e.message
    end

    # Estado para la administración: consulta el saldo (lectura, no cobra nada) y mide la
    # latencia. Nunca devuelve la llave; solo si es de prueba o real por su prefijo.
    def estado
      modo = @clave.to_s.start_with?("sk_live_", "rk_live_") ? "live" : "test"
      base = { proveedor: "Stripe", modo: modo, webhook_configurado: @secreto_webhook.present? }
      return base.merge(estado: "NO_CONFIGURADO", latencia_ms: nil, detalle: "Falta STRIPE_SECRET_KEY") if @clave.blank?

      inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      # retrieve(params = {}, opts = {}): la llave va en opts; en params viajaría como
      # parámetro de la consulta y Stripe respondería AuthenticationError.
      saldo = ::Stripe::Balance.retrieve({}, opciones)
      latencia = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio) * 1000).round
      base.merge(estado: "OPERATIVO", latencia_ms: latencia,
                 detalle: saldo.respond_to?(:livemode) && saldo.livemode ? "Cuenta en modo real" : "Cuenta en modo de prueba")
    rescue ::Stripe::AuthenticationError
      base.merge(estado: "CAIDO", latencia_ms: nil, detalle: "Stripe rechazó la llave")
    rescue ::Stripe::StripeError => e
      base.merge(estado: "CAIDO", latencia_ms: nil, detalle: "Stripe: #{e.class.name.demodulize}")
    end

    private

    def opciones
      raise PasarelaPago::SinConfigurar, "falta STRIPE_SECRET_KEY" if @clave.blank?

      { api_key: @clave }
    end

    # Errores de red o de Stripe: el cliente recibe 502 y puede reintentar.
    def llamar
      yield
    rescue ::Stripe::StripeError => e
      raise PasarelaPago::NoDisponible, "Stripe: #{e.message}"
    end
  end
end
