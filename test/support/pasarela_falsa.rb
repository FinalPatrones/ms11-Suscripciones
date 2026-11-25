# Pasarela de pagos para las pruebas: registra las llamadas y responde como Stripe.
class PasarelaFalsa
  attr_reader :checkouts, :portales, :cancelaciones, :pagos, :reembolsos
  # fallar_reembolso: true falla todos; un número falla a partir de ese reembolso (1 = el primero).
  attr_accessor :fallar, :suscripcion_cancelada, :fallar_reembolso, :estado_reembolso

  def initialize
    @checkouts = []
    @portales = []
    @cancelaciones = []
    @pagos = []
    @reembolsos = []
    @estado_reembolso = "exitoso"
  end

  def crear_checkout_pago(**datos)
    raise PasarelaPago::NoDisponible, "Stripe caído" if fallar

    @pagos << datos
    { id: "cs_pago_#{@pagos.size}", url: "https://checkout.stripe.com/c/pay/cs_pago_#{@pagos.size}" }
  end

  def reembolsar(payment_intent_id:, monto:, clave:, metadata: {})
    numero = @reembolsos.size + 1
    if fallar_reembolso == true || (fallar_reembolso.is_a?(Integer) && numero >= fallar_reembolso)
      raise PasarelaPago::NoDisponible, "Stripe rechazó el reembolso"
    end

    @reembolsos << { payment_intent_id: payment_intent_id, monto: monto, clave: clave, metadata: metadata }
    { id: "re_#{numero}", estado: estado_reembolso }
  end

  def crear_checkout(**datos)
    raise PasarelaPago::NoDisponible, "Stripe caído" if fallar

    @checkouts << datos
    { id: "cs_test_#{@checkouts.size}", url: "https://checkout.stripe.com/c/pay/cs_test_#{@checkouts.size}" }
  end

  def crear_portal(cliente_id:, retorno_url:)
    @portales << { cliente_id: cliente_id, retorno_url: retorno_url }
    "https://billing.stripe.com/p/session/test_#{cliente_id}"
  end

  def cancelar_al_final(id)
    @cancelaciones << id
    suscripcion_cancelada
  end

  def estado
    { proveedor: "Stripe", modo: "test", estado: fallar ? "CAIDO" : "OPERATIVO", latencia_ms: fallar ? nil : 12,
      detalle: "falsa", webhook_configurado: true }
  end

  def verificar_evento(cuerpo, firma)
    raise PasarelaPago::FirmaInvalida, "sin firma" if firma.blank?

    datos = JSON.parse(cuerpo)
    { id: datos["id"], tipo: datos["type"], creado_en: Time.zone.at(datos["created"]), objeto: datos.dig("data", "object") }
  end
end
