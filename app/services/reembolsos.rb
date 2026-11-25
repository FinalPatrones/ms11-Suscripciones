# Reembolsos a la tarjeta de los retiros de ms06. ms06 llama con el retiro en curso (y la
# cuenta del usuario bloqueada); ms11 reparte el monto entre los depósitos con saldo por
# devolver, del más nuevo al más viejo, y crea un reembolso de Stripe por cada uno.
#
# * Lo que no cabe en los depósitos (saldos anteriores a Stripe o ganancias) no se
#   reembolsa: ms06 lo envía por la transferencia del custodio.
# * Idempotente por el movimiento de ms06 (reintento de la misma petición) y por la clave
#   de idempotencia de Stripe (retiro:<movimiento>:<deposito>).
# * La fila del reembolso y lo reservado del depósito se guardan antes de llamar a
#   Stripe: así el webhook charge.refunded, que puede llegar antes de que Stripe
#   responda, ya sabe que ese reembolso lo pidió ms11 y no lo toma como externo.
module Reembolsos
  # Stripe rechazó el primer reembolso: no se devolvió nada y ms06 no hace el retiro.
  class Rechazado < StandardError; end

  module_function

  def reembolsable(usuario_id)
    Deposito.del_usuario(usuario_id).reembolsables.sum(&:disponible)
  end

  # Devuelve { reembolsado:, reembolsos: [{ deposito_id:, monto:, estado: }] }.
  def ejecutar(usuario_id:, movimiento_id:, monto:)
    hechos = Reembolso.vigentes.where(retiro_movimiento_id: movimiento_id).to_a
    return resumen(hechos) if hechos.any?

    restante = monto
    Deposito.del_usuario(usuario_id).reembolsables.each do |deposito|
      break unless restante.positive?

      reembolso = reservar(deposito, movimiento_id, restante)
      next unless reembolso

      begin
        resultado = PasarelaPago.actual.reembolsar(
          payment_intent_id: deposito.payment_intent_id, monto: reembolso.monto,
          clave: "retiro:#{movimiento_id}:#{deposito.id}", metadata: { retiro_movimiento_id: movimiento_id }
        )
        reembolso.update!(stripe_refund_id: resultado[:id], estado: resultado[:estado])
        raise PasarelaPago::NoDisponible, "Stripe respondió el reembolso como fallido" if resultado[:estado] == "fallido"
      rescue PasarelaPago::Error => e
        liberar(reembolso)
        Rails.logger.warn("Reembolso del retiro #{movimiento_id} sobre #{deposito.id} falló: #{e.message}")
        raise Rechazado, e.message if hechos.empty?

        break # Lo ya reembolsado se mantiene; el resto va por el custodio.
      end
      hechos << reembolso
      restante -= reembolso.monto
    end
    resumen(hechos)
  end

  # refund.updated / refund.failed: un reembolso que Stripe no pudo completar devuelve el
  # retiro al saldo en ms06.
  def actualizar(datos)
    reembolso = Reembolso.lock.find_by(stripe_refund_id: datos[:id])
    return nil if reembolso.nil? || reembolso.estado == "fallido" || datos[:estado] == "pendiente"

    if datos[:estado] == "exitoso"
      reembolso.update!(estado: "exitoso")
      return reembolso
    end

    liberar(reembolso)
    if reembolso.retiro_movimiento_id
      Ms06Fondos.actual.revertir(referencia: "STRIPE_REEMBOLSO_FALLIDO:#{reembolso.id}",
                                 usuario_id: reembolso.deposito.usuario_id, tipo: "RETIRO",
                                 movimiento_id: reembolso.retiro_movimiento_id, monto: reembolso.monto,
                                 motivo: "El reembolso a la tarjeta falló")
    end
    reembolso
  end

  def reservar(deposito, movimiento_id, restante)
    Deposito.transaction do
      deposito.lock!
      parte = [ restante, deposito.disponible ].min
      next nil unless parte.positive?

      deposito.update!(reembolsado: deposito.reembolsado + parte)
      deposito.reembolsos.create!(retiro_movimiento_id: movimiento_id, monto: parte)
    end
  end

  def liberar(reembolso)
    Deposito.transaction do
      deposito = Deposito.lock.find(reembolso.deposito_id)
      deposito.update!(reembolsado: [ deposito.reembolsado - reembolso.monto, 0 ].max)
      reembolso.update!(estado: "fallido")
    end
  end

  def resumen(reembolsos)
    { reembolsado: reembolsos.sum(&:monto).to_f,
      reembolsos: reembolsos.map { |r| { deposito_id: r.deposito_id, monto: r.monto.to_f, estado: r.estado } } }
  end
end
