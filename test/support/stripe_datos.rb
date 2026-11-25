# Objetos de Stripe con la forma de la API 2026-10-28 (verificada en modo de prueba el
# 12-nov): el periodo está en items.data[].current_period_end y la factura apunta a la
# suscripción en parent.subscription_details.
module StripeDatos
  USUARIO = "6f1d2a3b-4c5d-4e6f-8a9b-0c1d2e3f4a5b".freeze
  OTRO = "11111111-2222-4333-8444-555555555555".freeze
  INICIO = Time.utc(2026, 11, 12, 15, 0, 0)

  def sub_stripe(id: "sub_1", estado: "active", fin: INICIO + 30.days, cancelar: false, terminada: nil,
                 usuario: USUARIO, plan: "MENSUAL", intervalo: "month", motivo: nil)
    {
      "id" => id, "object" => "subscription", "customer" => "cus_1", "status" => estado,
      "cancel_at_period_end" => cancelar, "cancel_at" => (cancelar ? fin.to_i : nil),
      "ended_at" => terminada&.to_i, "metadata" => { "usuario_id" => usuario, "plan" => plan }.compact,
      "cancellation_details" => { "reason" => motivo },
      "items" => { "data" => [ { "current_period_start" => INICIO.to_i, "current_period_end" => fin.to_i,
                                 "price" => { "unit_amount" => 1200, "recurring" => { "interval" => intervalo } } } ] }
    }
  end

  def factura_stripe(id: "in_1", sub: "sub_1", estado: "paid", intento: 1, proximo: nil, usuario: USUARIO)
    {
      "id" => id, "object" => "invoice", "status" => estado, "currency" => "usd",
      "amount_paid" => estado == "paid" ? 1200 : 0, "amount_due" => 1200,
      "attempt_count" => intento, "next_payment_attempt" => proximo&.to_i,
      "parent" => { "type" => "subscription_details",
                    "subscription_details" => { "subscription" => sub,
                                                "metadata" => { "usuario_id" => usuario, "plan" => "MENSUAL" } } }
    }
  end

  def sesion_pago(deposito, pagada: true, intento: "pi_1")
    { "id" => deposito.checkout_session_id || "cs_pago_1", "object" => "checkout.session", "mode" => "payment",
      "payment_status" => pagada ? "paid" : "unpaid", "payment_intent" => intento,
      "client_reference_id" => deposito.usuario_id,
      "metadata" => { "tipo" => "deposito", "deposito_id" => deposito.id, "usuario_id" => deposito.usuario_id } }
  end

  def deposito_pagado(monto: "100", usuario: USUARIO, intento: "pi_#{SecureRandom.hex(4)}", pagado_en: Time.current)
    Deposito.create!(usuario_id: usuario, monto: BigDecimal(monto), estado: "pagado", payment_intent_id: intento,
                     checkout_session_id: "cs_#{SecureRandom.hex(4)}", pagado_en: pagado_en)
  end

  def evento_stripe(tipo, objeto, id: "evt_#{SecureRandom.hex(6)}", creado: INICIO)
    { id: id, tipo: tipo, creado_en: creado, objeto: objeto }
  end

  def evento_json(tipo, objeto, id: "evt_#{SecureRandom.hex(6)}", creado: INICIO)
    { id: id, object: "event", type: tipo, created: creado.to_i, data: { object: objeto } }.to_json
  end

  def eventos_publicados(tipo = nil)
    consulta = EventoOutbox.order(:creado_en)
    consulta = consulta.where(tipo: tipo) if tipo
    consulta.map(&:payload)
  end
end
