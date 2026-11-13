# Aplica a bd_suscripciones lo que dice Stripe y deja en el outbox, en la misma
# transacción, los eventos E20–E22 cuando el acceso premium cambia:
#
# * SuscripcionActivada: empieza o se renueva el periodo pagado, o se revierte una
#   cancelación programada. ms01 y ms07 dan premium hasta periodoFin.
# * SuscripcionCancelada: se programa la cancelación al final del periodo
#   (cancelarAlFinal: true, sigue premium hasta periodoFin) o la suscripción termina
#   (cancelarAlFinal: false).
# * PagoFallido: un cobro falló (uno por intento).
#
# Un evento de Stripe más viejo que el último aplicado se descarta.
module Sincronizador
  ESTADOS = {
    "active" => "activa", "trialing" => "activa",
    "past_due" => "pago_fallido", "unpaid" => "pago_fallido",
    "canceled" => "cancelada", "incomplete_expired" => "vencida"
  }.freeze

  module_function

  # ext: SuscripcionExterna (Pasarelas::Normalizar.suscripcion). Devuelve la suscripción o nil.
  def aplicar_suscripcion(ext, ocurrido_en:)
    Suscripcion.transaction do
      s = buscar_o_crear(ext[:id], ext[:usuario_id], ext[:plan], ext[:cliente_id])
      next nil if s.nil?
      next s if s.stripe_actualizado_en && ocurrido_en < s.stripe_actualizado_en

      antes = { estado: s.estado, periodo_fin: s.periodo_fin, cancelar: s.cancelar_al_final }
      s.estado = ESTADOS.fetch(ext[:estado_stripe], "pendiente")
      s.periodo_fin = s.estado == "cancelada" ? (ext[:terminada_en] || ocurrido_en) : (ext[:periodo_fin] || s.periodo_fin)
      s.cancelar_al_final = ext[:cancelar_al_final] && s.estado == "activa"
      s.cancelada_en ||= ocurrido_en if s.cancelar_al_final || s.estado == "cancelada"
      s.cancelada_en = nil if s.estado == "activa" && !s.cancelar_al_final
      s.stripe_cliente_id ||= ext[:cliente_id]
      s.stripe_actualizado_en = ocurrido_en
      s.save!
      publicar_transicion(s, antes, ocurrido_en, ext[:motivo])
      s
    end
  end

  # checkout.session.completed: liga el usuario con el cliente y la suscripción de Stripe.
  def ligar_checkout(sesion)
    Suscripcion.transaction do
      s = buscar_o_crear(sesion[:suscripcion_externa_id], sesion[:usuario_id], sesion[:plan], sesion[:cliente_id])
      s&.update!(stripe_cliente_id: s.stripe_cliente_id || sesion[:cliente_id])
      s
    end
  end

  # invoice.paid / invoice.payment_failed. Devuelve el pago o nil si no hay suscripción.
  def registrar_factura(fac, fallida:, ocurrido_en:)
    Suscripcion.transaction do
      s = buscar_o_crear(fac[:suscripcion_externa_id], fac[:usuario_id], fac[:plan], nil)
      next nil if s.nil?

      pago = Pago.lock.find_or_initialize_by(stripe_factura_id: fac[:id])
      pago.update!(suscripcion: s, monto: fac[:monto], moneda: fac[:moneda], intento: fac[:intento],
                   estado: fallida ? "fallido" : "pagado", proximo_intento: fallida ? fac[:proximo_intento] : nil,
                   fecha: ocurrido_en)
      publicar_pago_fallido(s, pago, ocurrido_en) if fallida
      pago
    end
  end

  def buscar_o_crear(externa_id, usuario_id, plan, cliente_id)
    return nil if externa_id.blank?

    s = Suscripcion.lock.find_by(stripe_suscripcion_id: externa_id)
    return s if s
    # Sin usuario no hay a quién darle premium (p. ej. una suscripción creada a mano en Stripe).
    return nil unless Uuid.valido?(usuario_id) && Planes::CODIGOS.include?(plan)

    Suscripcion.create!(usuario_id: usuario_id, plan: plan, stripe_suscripcion_id: externa_id,
                        stripe_cliente_id: cliente_id)
  end

  def publicar_transicion(s, antes, ocurrido_en, motivo)
    activa_antes = antes[:estado] == "activa"
    if s.estado == "cancelada"
      # Solo si llegó a dar premium: una que nunca se pagó termina sin aviso.
      publicar_cancelada(s, ocurrido_en, al_final: false, motivo: motivo) if %w[activa pago_fallido].include?(antes[:estado])
    elsif s.estado == "activa" && s.cancelar_al_final
      publicar_cancelada(s, ocurrido_en, al_final: true, motivo: motivo) unless activa_antes && antes[:cancelar]
    elsif s.estado == "activa"
      renovada = antes[:periodo_fin] != s.periodo_fin
      publicar_activada(s, ocurrido_en) if !activa_antes || antes[:cancelar] || renovada
    end
  end

  def datos_base(s)
    { usuarioId: s.usuario_id, suscripcionId: s.id, plan: s.plan }
  end

  def publicar_activada(s, ocurrido_en)
    EventoOutbox.registrar!("SuscripcionActivada", datos_base(s).merge(periodoFin: s.periodo_fin&.utc&.iso8601),
                            ocurrido_en: ocurrido_en)
  end

  def publicar_cancelada(s, ocurrido_en, al_final:, motivo:)
    EventoOutbox.registrar!("SuscripcionCancelada",
                            datos_base(s).merge(periodoFin: s.periodo_fin&.utc&.iso8601, cancelarAlFinal: al_final,
                                                motivo: motivo),
                            ocurrido_en: ocurrido_en)
  end

  def publicar_pago_fallido(s, pago, ocurrido_en)
    EventoOutbox.registrar!("PagoFallido",
                            { usuarioId: s.usuario_id, suscripcionId: s.id, pagoId: pago.id,
                              monto: format("%.2f", pago.monto), moneda: pago.moneda, intento: pago.intento,
                              proximoIntento: pago.proximo_intento&.utc&.iso8601 },
                            ocurrido_en: ocurrido_en)
  end
end
