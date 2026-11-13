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

    # Sesión de Checkout completada: { usuario_id:, cliente_id:, suscripcion_externa_id:, plan: }
    def sesion_checkout(obj)
      metadata = obj["metadata"] || {}
      {
        usuario_id: obj["client_reference_id"].presence || metadata["usuario_id"],
        cliente_id: id_de(obj["customer"]),
        suscripcion_externa_id: id_de(obj["subscription"]),
        plan: metadata["plan"]
      }
    end

    def hora(segundos) = segundos.present? ? Time.zone.at(segundos.to_i) : nil

    # Stripe manda un id o, si se expandió, el objeto.
    def id_de(valor) = valor.is_a?(Hash) ? valor["id"] : valor.presence
  end
end
