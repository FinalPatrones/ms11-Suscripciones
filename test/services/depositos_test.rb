require "test_helper"

class DepositosTest < ActiveSupport::TestCase
  def pasarela = PasarelaPago.actual
  def ms06 = Ms06Fondos.actual

  def procesar(tipo, objeto, id: "evt_#{SecureRandom.hex(6)}")
    ProcesadorWebhook.procesar(evento_stripe(tipo, objeto, id: id))
  end

  def pendiente(monto: "100")
    deposito, = Depositos.crear(usuario_id: USUARIO, monto: BigDecimal(monto))
    deposito
  end

  test "crear guarda el depósito pendiente y pide la sesión de pago con las URL de regreso" do
    deposito, url = Depositos.crear(usuario_id: USUARIO, monto: BigDecimal("250.50"))
    assert_equal [ "pendiente", BigDecimal("250.50"), "cs_pago_1" ], [ deposito.estado, deposito.monto, deposito.checkout_session_id ]
    assert_match %r{\Ahttps://checkout\.stripe\.com/}, url
    pedido = pasarela.pagos.last
    assert_equal [ deposito.id, USUARIO, "USD" ], [ pedido[:deposito_id], pedido[:usuario_id], pedido[:moneda] ]
    assert_equal "https://accionesud.online/app/fondos/deposito/exito?deposito=#{deposito.id}", pedido[:exito_url]
    assert_equal "https://accionesud.online/app/fondos/deposito/cancelado?deposito=#{deposito.id}", pedido[:cancelar_url]
  end

  test "si Stripe falla al crear no queda un depósito huérfano" do
    pasarela.fallar = true
    assert_raises(PasarelaPago::NoDisponible) { Depositos.crear(usuario_id: USUARIO, monto: BigDecimal("10")) }
    assert_equal 0, Deposito.count
  end

  test "el pago confirmado se acredita en ms06 una sola vez" do
    deposito = pendiente
    objeto = sesion_pago(deposito)
    assert_equal :procesado, procesar("checkout.session.completed", objeto, id: "evt_pago")
    assert_equal :duplicado, procesar("checkout.session.completed", objeto, id: "evt_pago")
    deposito.reload
    assert_equal [ "pagado", "pi_1" ], [ deposito.estado, deposito.payment_intent_id ]
    assert_equal [ { deposito_id: deposito.id, usuario_id: USUARIO, monto: BigDecimal("100") } ], ms06.acreditados
    # Otro evento de la misma sesión (p. ej. async_payment_succeeded) no vuelve a acreditar.
    procesar("checkout.session.async_payment_succeeded", objeto)
    assert_equal 1, ms06.acreditados.size
  end

  test "con ms06 caído no se guarda el evento: Stripe lo reintenta" do
    deposito = pendiente
    ms06.caido = true
    assert_raises(Ms06Fondos::NoDisponible) { procesar("checkout.session.completed", sesion_pago(deposito), id: "evt_r") }
    assert_equal [ "pendiente", 0 ], [ deposito.reload.estado, EventoStripe.count ]
    ms06.caido = false
    assert_equal :procesado, procesar("checkout.session.completed", sesion_pago(deposito), id: "evt_r")
    assert_equal "pagado", deposito.reload.estado
  end

  test "un pago asíncrono sin confirmar espera y luego se acredita" do
    deposito = pendiente
    procesar("checkout.session.completed", sesion_pago(deposito, pagada: false))
    assert_equal [ "pendiente", "pi_1", 0 ], [ deposito.reload.estado, deposito.payment_intent_id, ms06.acreditados.size ]
    procesar("checkout.session.async_payment_succeeded", sesion_pago(deposito))
    assert_equal "pagado", deposito.reload.estado
  end

  test "si ms06 no lo acepta (límite del custodio) el pago vuelve completo a la tarjeta" do
    deposito = pendiente(monto: "80")
    ms06.rechazo = "LIMITE_OPERACIONES"
    procesar("checkout.session.completed", sesion_pago(deposito))
    deposito.reload
    assert_equal [ "rechazado", "LIMITE_OPERACIONES", BigDecimal("80") ], [ deposito.estado, deposito.motivo_fallo, deposito.reembolsado ]
    assert_equal [ [ "pi_1", BigDecimal("80"), "devolucion:#{deposito.id}" ] ],
                 pasarela.reembolsos.map { |r| [ r[:payment_intent_id], r[:monto], r[:clave] ] }
  end

  test "tarjeta rechazada: guarda el motivo y el depósito sigue pendiente para reintentar" do
    deposito = pendiente
    intento = { "id" => "pi_9", "metadata" => { "deposito_id" => deposito.id },
                "last_payment_error" => { "code" => "card_declined", "decline_code" => "insufficient_funds" } }
    procesar("payment_intent.payment_failed", intento)
    assert_equal [ "pendiente", "insufficient_funds" ], [ deposito.reload.estado, deposito.motivo_fallo ]
    # Sin decline_code queda el code.
    procesar("payment_intent.payment_failed", intento.merge("last_payment_error" => { "code" => "incorrect_cvc" }))
    assert_equal "incorrect_cvc", deposito.reload.motivo_fallo
    # Un pago luego exitoso limpia el motivo.
    procesar("checkout.session.completed", sesion_pago(deposito, intento: "pi_9"))
    assert_equal [ "pagado", nil ], [ deposito.reload.estado, deposito.motivo_fallo ]
  end

  test "sesión vencida o pago asíncrono fallido cierran el depósito" do
    vencido = pendiente
    procesar("checkout.session.expired", sesion_pago(vencido, pagada: false))
    assert_equal [ "vencido", "expired" ], [ vencido.reload.estado, vencido.motivo_fallo ]
    fallido = pendiente
    procesar("checkout.session.async_payment_failed", sesion_pago(fallido, pagada: false))
    assert_equal "fallido", fallido.reload.estado
    # Una sesión vencida de suscripción no es asunto de los depósitos.
    assert_equal :ignorado, procesar("checkout.session.expired", { "id" => "cs_x", "mode" => "subscription" })
  end

  test "un reembolso hecho desde el Dashboard se descuenta en ms06; el que pidió ms11 no" do
    deposito = deposito_pagado(monto: "100", intento: "pi_d")
    deposito.update!(reembolsado: BigDecimal("30")) # 30 de un retiro
    procesar("charge.refunded", { "payment_intent" => "pi_d", "amount_refunded" => 3000 }, id: "evt_propio")
    assert_empty ms06.reversos
    procesar("charge.refunded", { "payment_intent" => "pi_d", "amount_refunded" => 5000 }, id: "evt_dash")
    assert_equal [ [ "STRIPE_REEMBOLSO:evt_dash", "DEPOSITO", BigDecimal("20") ] ],
                 ms06.reversos.map { |r| [ r[:referencia], r[:tipo], r[:monto] ] }
    assert_equal BigDecimal("50"), deposito.reload.disponible
  end

  test "un contracargo revierte lo que quede del depósito" do
    deposito = deposito_pagado(monto: "100", intento: "pi_c")
    procesar("charge.dispute.created", { "id" => "dp_1", "payment_intent" => "pi_c", "amount" => 10_000 })
    assert_equal [ [ "STRIPE_DISPUTA:dp_1", deposito.id, BigDecimal("100") ] ],
                 ms06.reversos.map { |r| [ r[:referencia], r[:deposito_id], r[:monto] ] }
    assert_equal 0, deposito.reload.disponible
  end

  test "eventos de pagos que ms11 no conoce no fallan" do
    assert_equal :procesado, procesar("charge.refunded", { "payment_intent" => "pi_nadie", "amount_refunded" => 100 })
    assert_equal :procesado, procesar("charge.dispute.created", { "id" => "dp_x", "payment_intent" => "pi_nadie", "amount" => 1 })
    assert_equal :procesado, procesar("payment_intent.payment_failed", { "id" => "pi_nadie" })
    assert_equal :procesado, procesar("checkout.session.completed", { "id" => "cs_nadie", "mode" => "payment" })
    assert_empty ms06.reversos
  end
end
