require "test_helper"

class ProcesadorWebhookTest < ActiveSupport::TestCase
  test "un evento repetido no se aplica dos veces" do
    evento = evento_stripe("customer.subscription.created", sub_stripe, id: "evt_1")
    assert_equal :procesado, ProcesadorWebhook.procesar(evento)
    assert_equal :duplicado, ProcesadorWebhook.procesar(evento)
    assert_equal [ 1, 1, 1 ], [ EventoStripe.count, Suscripcion.count, EventoOutbox.count ]
  end

  test "checkout completado liga el usuario con el cliente y la suscripción de Stripe" do
    sesion = { "client_reference_id" => USUARIO, "customer" => "cus_7", "subscription" => "sub_7",
               "metadata" => { "usuario_id" => USUARIO, "plan" => "ANUAL" } }
    ProcesadorWebhook.procesar(evento_stripe("checkout.session.completed", sesion))
    s = Suscripcion.sole
    assert_equal [ "pendiente", "ANUAL", "cus_7", "sub_7" ], [ s.estado, s.plan, s.stripe_cliente_id, s.stripe_suscripcion_id ]
    ProcesadorWebhook.procesar(evento_stripe("customer.subscription.updated", sub_stripe(id: "sub_7", plan: "ANUAL")))
    assert_equal "activa", s.reload.estado
  end

  test "facturas pagadas y fallidas" do
    ProcesadorWebhook.procesar(evento_stripe("customer.subscription.created", sub_stripe))
    ProcesadorWebhook.procesar(evento_stripe("invoice.paid", factura_stripe))
    ProcesadorWebhook.procesar(evento_stripe("invoice.payment_failed", factura_stripe(id: "in_2", estado: "open")))
    assert_equal %w[pagado fallido], Pago.order(:stripe_factura_id).pluck(:estado)
    assert_equal 1, eventos_publicados("PagoFallido").size
  end

  test "los tipos que ms11 no usa se anotan y se ignoran" do
    assert_equal :ignorado, ProcesadorWebhook.procesar(evento_stripe("customer.created", { "id" => "cus_1" }))
    assert_equal 1, EventoStripe.count
  end
end
