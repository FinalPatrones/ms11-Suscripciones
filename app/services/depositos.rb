# Depósitos de fondos con Stripe Checkout (mode=payment). ms11 guarda el lado de Stripe y
# avisa a ms06, que es el libro contable:
#
# * crear: el depósito pendiente y su sesión de Checkout (lo pide ms06 tras validar al
#   usuario y los límites del custodio).
# * completar: Stripe confirmó el pago → ms06 acredita. Si ms06 no responde se lanza
#   Ms06Fondos::NoDisponible: el webhook responde 503 y Stripe lo reintenta. Si ms06 lo
#   rechaza (p. ej. ya hubo un depósito hoy), se devuelve el pago completo a la tarjeta.
# * fallos de pago, sesiones vencidas, reembolsos hechos desde el Dashboard y contracargos.
module Depositos
  MONTO_MAXIMO = BigDecimal("999999999.99")

  module_function

  def crear(usuario_id:, monto:)
    deposito = Deposito.create!(usuario_id: usuario_id, monto: monto)
    base = "#{Rails.configuration.x.app_url}/app/fondos/deposito"
    sesion = PasarelaPago.actual.crear_checkout_pago(
      deposito_id: deposito.id, usuario_id: usuario_id, monto: monto, moneda: deposito.moneda,
      exito_url: "#{base}/exito?deposito=#{deposito.id}", cancelar_url: "#{base}/cancelado?deposito=#{deposito.id}"
    )
    deposito.update!(checkout_session_id: sesion[:id])
    [ deposito, sesion[:url] ]
  rescue PasarelaPago::Error
    deposito&.destroy
    raise
  end

  # ses: Pasarelas::Normalizar.sesion_checkout. Devuelve el depósito o nil.
  def completar(ses)
    deposito = buscar(ses)
    return nil unless deposito

    deposito.payment_intent_id ||= ses[:payment_intent_id]
    if !ses[:pagada] || deposito.estado != "pendiente"
      deposito.save!
      return deposito
    end

    deposito.update!(estado: "pagado", pagado_en: Time.current, motivo_fallo: nil)
    resultado = Ms06Fondos.actual.acreditar(deposito)
    devolver(deposito, resultado.last) if resultado.is_a?(Array)
    deposito
  end

  # Pago asíncrono fallido o sesión vencida: el depósito no se acreditará nunca.
  def cerrar(ses, estado)
    deposito = buscar(ses)
    return nil unless deposito && deposito.estado == "pendiente"

    deposito.update!(estado: estado, motivo_fallo: deposito.motivo_fallo || (estado == "vencido" ? "expired" : "pago_fallido"))
    deposito
  end

  # Un intento de cobro rechazado (tarjeta rechazada, fondos insuficientes…). El usuario
  # puede intentar con otra tarjeta en la misma sesión: el depósito sigue pendiente.
  def registrar_fallo(intento)
    deposito = Deposito.lock.find_by(id: intento[:deposito_id]) if Uuid.valido?(intento[:deposito_id].to_s)
    deposito ||= Deposito.lock.find_by(payment_intent_id: intento[:id])
    return nil unless deposito && deposito.estado == "pendiente"

    deposito.update!(motivo_fallo: intento[:motivo], payment_intent_id: deposito.payment_intent_id || intento[:id])
    deposito
  end

  # charge.refunded: lo que Stripe ya devolvió y ms11 no pidió (un reembolso hecho desde el
  # Dashboard) se descuenta del saldo en ms06.
  def reembolso_externo(cargo, evento_id)
    deposito = Deposito.lock.find_by(payment_intent_id: cargo[:payment_intent_id])
    return nil unless deposito && deposito.estado == "pagado"

    extra = cargo[:reembolsado] - deposito.reembolsado - deposito.reembolsado_externo
    return deposito unless extra.positive?

    deposito.update!(reembolsado_externo: deposito.reembolsado_externo + extra)
    Ms06Fondos.actual.revertir(referencia: "STRIPE_REEMBOLSO:#{evento_id}", usuario_id: deposito.usuario_id,
                               tipo: "DEPOSITO", deposito_id: deposito.id, monto: extra,
                               motivo: "Reembolso del depósito hecho desde Stripe")
    deposito
  end

  # charge.dispute.created: el banco del cliente reclamó el pago; se descuenta del saldo.
  def disputa(disputa)
    deposito = Deposito.lock.find_by(payment_intent_id: disputa[:payment_intent_id])
    return nil unless deposito && deposito.estado == "pagado"

    monto = [ disputa[:monto], deposito.disponible ].min
    return deposito unless monto.positive?

    deposito.update!(disputado: deposito.disputado + monto)
    Ms06Fondos.actual.revertir(referencia: "STRIPE_DISPUTA:#{disputa[:id]}", usuario_id: deposito.usuario_id,
                               tipo: "DEPOSITO", deposito_id: deposito.id, monto: monto,
                               motivo: "Contracargo del depósito")
    deposito
  end

  # Devuelve a la tarjeta lo que quede del depósito y lo marca rechazado: ms06 no lo
  # acreditó o lo revirtió (el custodio rechazó la transferencia).
  def devolver(deposito, motivo)
    deposito.lock!
    monto = deposito.disponible
    if monto.positive?
      deposito.reembolsado += monto
      reembolso = deposito.reembolsos.create!(monto: monto)
      resultado = PasarelaPago.actual.reembolsar(payment_intent_id: deposito.payment_intent_id, monto: monto,
                                                 clave: "devolucion:#{deposito.id}", metadata: { deposito_id: deposito.id })
      reembolso.update!(stripe_refund_id: resultado[:id], estado: resultado[:estado])
    end
    deposito.update!(estado: "rechazado", motivo_fallo: motivo.to_s[0, 60])
    deposito
  end

  def buscar(ses)
    deposito = Deposito.lock.find_by(id: ses[:deposito_id]) if Uuid.valido?(ses[:deposito_id].to_s)
    deposito || (ses[:id] && Deposito.lock.find_by(checkout_session_id: ses[:id]))
  end
end
