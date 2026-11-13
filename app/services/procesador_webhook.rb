# Procesa un evento de Stripe ya verificado. Idempotente: el id del evento (evt_…) se
# guarda en eventos_stripe en la misma transacción que sus efectos, así que un reenvío
# de Stripe o dos entregas simultáneas no duplican nada.
module ProcesadorWebhook
  SUSCRIPCION = %w[customer.subscription.created customer.subscription.updated customer.subscription.deleted
                   customer.subscription.paused customer.subscription.resumed].freeze

  module_function

  # evento: { id:, tipo:, creado_en:, objeto: }. Devuelve :procesado, :ignorado o :duplicado.
  def procesar(evento)
    EventoStripe.transaction do
      EventoStripe.create!(stripe_evento_id: evento[:id], tipo: evento[:tipo], recibido_en: Time.current)
      aplicar(evento)
    end
  rescue ActiveRecord::RecordNotUnique
    :duplicado
  end

  def aplicar(evento)
    objeto = evento[:objeto]
    cuando = evento[:creado_en]
    case evento[:tipo]
    when "checkout.session.completed"
      Sincronizador.ligar_checkout(Pasarelas::Normalizar.sesion_checkout(objeto))
    when *SUSCRIPCION
      Sincronizador.aplicar_suscripcion(Pasarelas::Normalizar.suscripcion(objeto), ocurrido_en: cuando)
    when "invoice.paid"
      Sincronizador.registrar_factura(Pasarelas::Normalizar.factura(objeto), fallida: false, ocurrido_en: cuando)
    when "invoice.payment_failed"
      Sincronizador.registrar_factura(Pasarelas::Normalizar.factura(objeto), fallida: true, ocurrido_en: cuando)
    else
      return :ignorado
    end
    :procesado
  end
end
