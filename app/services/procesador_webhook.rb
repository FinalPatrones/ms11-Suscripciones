# Procesa un evento de Stripe ya verificado. Idempotente: el id del evento (evt_…) se
# guarda en eventos_stripe en la misma transacción que sus efectos, así que un reenvío
# de Stripe o dos entregas simultáneas no duplican nada. Si ms06 no responde al acreditar
# o revertir un depósito, la transacción se deshace (Ms06Fondos::NoDisponible) y Stripe
# reintenta el evento.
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

  REEMBOLSO = %w[refund.updated refund.failed charge.refund.updated].freeze

  def aplicar(evento)
    objeto = evento[:objeto]
    cuando = evento[:creado_en]
    normalizar = Pasarelas::Normalizar
    case evento[:tipo]
    when "checkout.session.completed"
      if normalizar.deposito?(objeto)
        Depositos.completar(normalizar.sesion_checkout(objeto))
      else
        Sincronizador.ligar_checkout(normalizar.sesion_checkout(objeto))
      end
    when "checkout.session.async_payment_succeeded"
      Depositos.completar(normalizar.sesion_checkout(objeto))
    when "checkout.session.async_payment_failed"
      Depositos.cerrar(normalizar.sesion_checkout(objeto), "fallido")
    when "checkout.session.expired"
      return :ignorado unless normalizar.deposito?(objeto)

      Depositos.cerrar(normalizar.sesion_checkout(objeto), "vencido")
    when "payment_intent.payment_failed"
      Depositos.registrar_fallo(normalizar.intento_pago(objeto))
    when "charge.refunded"
      Depositos.reembolso_externo(normalizar.cargo(objeto), evento[:id])
    when "charge.dispute.created"
      Depositos.disputa(normalizar.disputa(objeto))
    when *REEMBOLSO
      Reembolsos.actualizar(normalizar.reembolso(objeto))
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
