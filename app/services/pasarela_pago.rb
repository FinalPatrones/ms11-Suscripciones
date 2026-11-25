# Puerto PasarelaPago: lo que ms11 necesita de la pasarela de pagos. La lógica de planes
# y suscripciones no conoce a Stripe; en producción el adaptador es Pasarelas::Stripe y
# en las pruebas una pasarela falsa.
#
# Métodos del adaptador:
#   crear_checkout(usuario_id:, plan:, cliente_id:, exito_url:, cancelar_url:) -> { id:, url: }
#   crear_portal(cliente_id:, retorno_url:)                                     -> url
#   crear_checkout_pago(deposito_id:, usuario_id:, monto:, moneda:, exito_url:, cancelar_url:)
#                                                                               -> { id:, url: }
#   reembolsar(payment_intent_id:, monto:, clave:, metadata:)                   -> { id:, estado: }
#     (estado: "exitoso", "pendiente" o "fallido"; clave = idempotency key de Stripe)
#   cancelar_al_final(suscripcion_externa_id)                                   -> SuscripcionExterna (Hash)
#   verificar_evento(cuerpo, firma)                                             -> { id:, tipo:, creado_en:, objeto: }
#   estado                                                                      -> { proveedor:, modo:, estado:, latencia_ms:, detalle:, webhook_configurado: }
module PasarelaPago
  class Error < StandardError; end
  class FirmaInvalida < Error; end
  class EventoInvalido < Error; end
  class NoDisponible < Error; end
  class SinConfigurar < Error; end

  class << self
    attr_writer :actual

    def actual
      @actual ||= Pasarelas::Stripe.new(clave: ENV["STRIPE_SECRET_KEY"], secreto_webhook: ENV["STRIPE_WEBHOOK_SECRET"])
    end
  end
end
