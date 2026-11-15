# Pasarela de pagos para las pruebas: registra las llamadas y responde como Stripe.
class PasarelaFalsa
  attr_reader :checkouts, :portales, :cancelaciones
  attr_accessor :fallar, :suscripcion_cancelada

  def initialize
    @checkouts = []
    @portales = []
    @cancelaciones = []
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
