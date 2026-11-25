require "test_helper"

class ReembolsosTest < ActiveSupport::TestCase
  MOVIMIENTO = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee".freeze

  def pasarela = PasarelaPago.actual
  def ms06 = Ms06Fondos.actual

  test "reparte el retiro entre los depósitos, del más nuevo al más viejo" do
    viejo = deposito_pagado(monto: "100", intento: "pi_viejo", pagado_en: 2.days.ago)
    nuevo = deposito_pagado(monto: "50", intento: "pi_nuevo", pagado_en: 1.day.ago)
    deposito_pagado(monto: "500", usuario: OTRO)
    assert_equal BigDecimal("150"), Reembolsos.reembolsable(USUARIO)

    resultado = Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("80"))
    assert_equal 80.0, resultado[:reembolsado]
    assert_equal [ [ "pi_nuevo", BigDecimal("50"), "retiro:#{MOVIMIENTO}:#{nuevo.id}" ],
                   [ "pi_viejo", BigDecimal("30"), "retiro:#{MOVIMIENTO}:#{viejo.id}" ] ],
                 pasarela.reembolsos.map { |r| [ r[:payment_intent_id], r[:monto], r[:clave] ] }
    assert_equal [ BigDecimal("0"), BigDecimal("70") ], [ nuevo.reload.disponible, viejo.reload.disponible ]
    assert_equal BigDecimal("70"), Reembolsos.reembolsable(USUARIO)
  end

  test "lo que no cabe en los depósitos no se reembolsa (va por el custodio)" do
    deposito_pagado(monto: "40")
    resultado = Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("100"))
    assert_equal 40.0, resultado[:reembolsado]
    sin_depositos = Reembolsos.ejecutar(usuario_id: OTRO, movimiento_id: SecureRandom.uuid, monto: BigDecimal("10"))
    assert_equal({ reembolsado: 0.0, reembolsos: [] }, sin_depositos)
  end

  test "un reintento del mismo retiro no reembolsa dos veces" do
    deposito_pagado(monto: "100")
    primero = Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("60"))
    segundo = Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("60"))
    assert_equal primero, segundo
    assert_equal 1, pasarela.reembolsos.size
  end

  test "si Stripe rechaza el primer reembolso no se devuelve nada" do
    deposito = deposito_pagado(monto: "100")
    pasarela.fallar_reembolso = true
    assert_raises(Reembolsos::Rechazado) do
      Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("50"))
    end
    assert_equal [ BigDecimal("100"), [ "fallido" ] ], [ deposito.reload.disponible, Reembolso.pluck(:estado) ]
  end

  test "si falla uno después del primero se queda con lo ya reembolsado" do
    deposito_pagado(monto: "30", pagado_en: 1.day.ago)
    deposito_pagado(monto: "30", pagado_en: 2.days.ago)
    pasarela.fallar_reembolso = 2
    resultado = Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("50"))
    assert_equal 30.0, resultado[:reembolsado]
    assert_equal BigDecimal("30"), Reembolsos.reembolsable(USUARIO)
  end

  test "un reembolso que Stripe responde fallido cuenta como rechazo" do
    deposito_pagado(monto: "100")
    pasarela.estado_reembolso = "fallido"
    assert_raises(Reembolsos::Rechazado) do
      Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("10"))
    end
  end

  test "un reembolso que falla después devuelve el retiro al saldo en ms06" do
    deposito = deposito_pagado(monto: "100")
    pasarela.estado_reembolso = "pendiente"
    Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("40"))
    reembolso = Reembolso.last
    assert_equal [ "re_1", "pendiente" ], [ reembolso.stripe_refund_id, reembolso.estado ]

    ProcesadorWebhook.procesar(evento_stripe("refund.updated", { "id" => "re_1", "status" => "pending" }))
    assert_equal "pendiente", reembolso.reload.estado
    ProcesadorWebhook.procesar(evento_stripe("refund.failed", { "id" => "re_1", "status" => "failed" }))
    assert_equal [ "fallido", BigDecimal("100") ], [ reembolso.reload.estado, deposito.reload.disponible ]
    assert_equal [ [ "STRIPE_REEMBOLSO_FALLIDO:#{reembolso.id}", "RETIRO", MOVIMIENTO, BigDecimal("40") ] ],
                 ms06.reversos.map { |r| [ r[:referencia], r[:tipo], r[:movimiento_id], r[:monto] ] }
    # Repetido: no revierte otra vez.
    ProcesadorWebhook.procesar(evento_stripe("refund.updated", { "id" => "re_1", "status" => "failed" }))
    assert_equal 1, ms06.reversos.size
  end

  test "un reembolso exitoso queda exitoso y uno desconocido se ignora" do
    deposito_pagado(monto: "100")
    pasarela.estado_reembolso = "pendiente"
    Reembolsos.ejecutar(usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: BigDecimal("10"))
    ProcesadorWebhook.procesar(evento_stripe("charge.refund.updated", { "id" => "re_1", "status" => "succeeded" }))
    assert_equal "exitoso", Reembolso.last.estado
    assert_nil Reembolsos.actualizar(id: "re_nadie", estado: "fallido")
  end
end
