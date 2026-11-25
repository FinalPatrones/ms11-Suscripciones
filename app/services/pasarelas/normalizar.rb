module Pasarelas
  # Traduce los objetos de Stripe (JSON con claves string, API 2026-10-28) a hashes de
  # ms11. Desde la API "basil" el periodo vive en cada ítem de la suscripción y la
  # factura apunta a su suscripción en parent.subscription_details.
  module Normalizar
    module_function

    # SuscripcionExterna: { id:, cliente_id:, estado_stripe:, periodo_fin:, cancelar_al_final:,
    #                       terminada_en:, usuario_id:, plan:, motivo: }
    def suscripcion(obj)
      item = obj.dig("items", "data", 0) || {}
      metadata = obj["metadata"] || {}
      {
        id: obj["id"],
        cliente_id: id_de(obj["customer"]),
        estado_stripe: obj["status"],
        periodo_fin: hora(item["current_period_end"] || obj["current_period_end"]),
        cancelar_al_final: obj["cancel_at_period_end"] == true || obj["cancel_at"].present?,
        terminada_en: hora(obj["ended_at"]),
        usuario_id: metadata["usuario_id"],
        plan: metadata["plan"].presence || Planes.por_intervalo_stripe(item.dig("price", "recurring", "interval"))&.codigo,
        motivo: obj.dig("cancellation_details", "reason")
      }
    end

    # FacturaExterna: { id:, suscripcion_externa_id:, monto:, moneda:, intento:, proximo_intento:, usuario_id:, plan: }
    def factura(obj)
      detalles = obj.dig("parent", "subscription_details") || {}
      metadata = detalles["metadata"] || {}
      cobrado = obj["status"] == "paid" ? obj["amount_paid"] : obj["amount_due"]
      {
        id: obj["id"],
        suscripcion_externa_id: id_de(detalles["subscription"] || obj["subscription"]),
        monto: BigDecimal(cobrado.to_i) / 100,
        moneda: obj["currency"].to_s.upcase,
        intento: [ obj["attempt_count"].to_i, 1 ].max,
        proximo_intento: hora(obj["next_payment_attempt"]),
        usuario_id: metadata["usuario_id"],
        plan: metadata["plan"]
      }
    end

    # Sesión de Checkout: { id:, modo:, pagada:, usuario_id:, cliente_id:, suscripcion_externa_id:, plan:,
    #                       deposito_id:, payment_intent_id: }
    def sesion_checkout(obj)
      metadata = obj["metadata"] || {}
      {
        id: obj["id"],
        modo: obj["mode"],
        pagada: obj["payment_status"] == "paid",
        usuario_id: obj["client_reference_id"].presence || metadata["usuario_id"],
        cliente_id: id_de(obj["customer"]),
        suscripcion_externa_id: id_de(obj["subscription"]),
        plan: metadata["plan"],
        deposito_id: metadata["deposito_id"],
        payment_intent_id: id_de(obj["payment_intent"])
      }
    end

    # Depósito de fondos: una sesión de pago único o con metadata.tipo = deposito.
    def deposito?(obj) = obj["mode"] == "payment" || obj.dig("metadata", "tipo") == "deposito"

    # PaymentIntent fallido: { id:, deposito_id:, motivo: } (decline_code o code de Stripe).
    def intento_pago(obj)
      error = obj["last_payment_error"] || {}
      { id: obj["id"], deposito_id: obj.dig("metadata", "deposito_id"),
        motivo: (error["decline_code"].presence || error["code"].presence || "pago_fallido").to_s[0, 60] }
    end

    # Cargo reembolsado: { payment_intent_id:, reembolsado: } (total acumulado en Stripe).
    def cargo(obj)
      { payment_intent_id: id_de(obj["payment_intent"]), reembolsado: BigDecimal(obj["amount_refunded"].to_i) / 100 }
    end

    # Contracargo: { id:, payment_intent_id:, monto: }
    def disputa(obj)
      { id: obj["id"], payment_intent_id: id_de(obj["payment_intent"]), monto: BigDecimal(obj["amount"].to_i) / 100 }
    end

    ESTADOS_REEMBOLSO = { "succeeded" => "exitoso", "failed" => "fallido", "canceled" => "fallido" }.freeze

    # Reembolso: { id:, estado: } con estado exitoso, pendiente o fallido.
    def reembolso(obj)
      { id: obj["id"], estado: ESTADOS_REEMBOLSO.fetch(obj["status"], "pendiente") }
    end

    def hora(segundos) = segundos.present? ? Time.zone.at(segundos.to_i) : nil

    # Stripe manda un id o, si se expandió, el objeto.
    def id_de(valor) = valor.is_a?(Hash) ? valor["id"] : valor.presence
  end
end
