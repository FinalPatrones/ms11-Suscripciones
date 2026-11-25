require "test_helper"

class WebhooksControllerTest < ActionDispatch::IntegrationTest
  SECRETO = "whsec_prueba".freeze

  setup { PasarelaPago.actual = Pasarelas::Stripe.new(clave: "sk_test_x", secreto_webhook: SECRETO) }

  def enviar(cuerpo, firma)
    post "/webhooks/stripe", params: cuerpo, headers: { "Content-Type" => "application/json", "Stripe-Signature" => firma }
  end

  def firma(cuerpo)
    ahora = Time.now
    Stripe::Webhook::Signature.generate_header(ahora, Stripe::Webhook::Signature.compute_signature(ahora, cuerpo, SECRETO))
  end

  test "un evento firmado activa la suscripción una sola vez aunque Stripe lo reenvíe" do
    cuerpo = evento_json("customer.subscription.created", sub_stripe, id: "evt_1")
    2.times do
      enviar(cuerpo, firma(cuerpo))
      assert_response :ok
      assert_equal({ "recibido" => true }, response.parsed_body)
    end
    assert_equal [ 1, 1 ], [ Suscripcion.where(estado: "activa").count, EventoOutbox.count ]
  end

  test "firma inválida es 401 y no toca nada" do
    cuerpo = evento_json("customer.subscription.created", sub_stripe)
    enviar(cuerpo, "t=#{Time.now.to_i},v1=#{'0' * 64}")
    assert_response :unauthorized
    assert_equal "firma_invalida", response.parsed_body["codigo"]
    assert_equal 0, EventoStripe.count
  end

  test "un cuerpo firmado pero mal formado es 400" do
    enviar("[]", firma("[]"))
    assert_response :bad_request
  end

  test "si ms06 no acredita el depósito responde 503 para que Stripe reintente" do
    deposito = Deposito.create!(usuario_id: USUARIO, monto: 50, checkout_session_id: "cs_w")
    Ms06Fondos.actual.caido = true
    cuerpo = evento_json("checkout.session.completed", sesion_pago(deposito), id: "evt_dep")
    enviar(cuerpo, firma(cuerpo))
    assert_response :service_unavailable
    assert_equal [ "ms06_no_disponible", 0 ], [ response.parsed_body["codigo"], EventoStripe.count ]
    Ms06Fondos.actual.caido = false
    enviar(cuerpo, firma(cuerpo))
    assert_response :ok
    assert_equal "pagado", deposito.reload.estado
  end
end
