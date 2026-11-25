require "test_helper"

class InternoPagosControllerTest < ActionDispatch::IntegrationTest
  MOVIMIENTO = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee".freeze

  test "crea el depósito y devuelve la URL de Stripe" do
    post "/interno/pagos/depositos", params: { usuario_id: USUARIO, monto: "150.25" }, as: :json
    assert_response :created
    deposito = Deposito.find(response.parsed_body["deposito_id"])
    assert_equal [ USUARIO, BigDecimal("150.25"), "pendiente" ], [ deposito.usuario_id, deposito.monto, deposito.estado ]
    assert_match %r{\Ahttps://checkout\.stripe\.com/}, response.parsed_body["url"]
  end

  test "valida usuario y monto" do
    [ { usuario_id: "x", monto: "10" }, { usuario_id: USUARIO, monto: "0" }, { usuario_id: USUARIO, monto: "1.234" },
      { usuario_id: USUARIO, monto: "abc" }, { usuario_id: USUARIO } ].each do |cuerpo|
      post "/interno/pagos/depositos", params: cuerpo, as: :json
      assert_response :bad_request, cuerpo.inspect
      assert_equal "datos_invalidos", response.parsed_body["codigo"]
    end
  end

  test "con Stripe sin configurar responde 503 y caído 502" do
    PasarelaPago.actual = Pasarelas::Stripe.new(clave: nil, secreto_webhook: nil)
    post "/interno/pagos/depositos", params: { usuario_id: USUARIO, monto: "10" }, as: :json
    assert_response :service_unavailable
    PasarelaPago.actual = PasarelaFalsa.new.tap { |p| p.fallar = true }
    post "/interno/pagos/depositos", params: { usuario_id: USUARIO, monto: "10" }, as: :json
    assert_response :bad_gateway
  end

  test "consulta un depósito solo de su dueño" do
    deposito = deposito_pagado(monto: "70")
    get "/interno/pagos/depositos/#{deposito.id}", params: { usuario_id: USUARIO }
    assert_response :ok
    assert_equal [ "pagado", 70.0 ], [ response.parsed_body["estado"], response.parsed_body["monto"] ]
    get "/interno/pagos/depositos/#{deposito.id}", params: { usuario_id: OTRO }
    assert_response :not_found
    get "/interno/pagos/depositos/no-es-uuid", params: { usuario_id: USUARIO }
    assert_response :not_found
  end

  test "reembolsable y reembolso de un retiro" do
    deposito_pagado(monto: "100")
    get "/interno/pagos/reembolsable", params: { usuario_id: USUARIO }
    assert_equal 100.0, response.parsed_body["reembolsable"]

    post "/interno/pagos/reembolsos", params: { usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: "120" }, as: :json
    assert_response :created
    assert_equal 100.0, response.parsed_body["reembolsado"]
    post "/interno/pagos/reembolsos", params: { usuario_id: USUARIO, movimiento_id: "x", monto: "1" }, as: :json
    assert_response :bad_request
  end

  test "si Stripe rechaza el reembolso responde 409" do
    deposito_pagado(monto: "100")
    PasarelaPago.actual.fallar_reembolso = true
    post "/interno/pagos/reembolsos", params: { usuario_id: USUARIO, movimiento_id: MOVIMIENTO, monto: "10" }, as: :json
    assert_response :conflict
    assert_equal "reembolso_rechazado", response.parsed_body["codigo"]
  end

  test "devolución de un depósito que el custodio rechazó" do
    deposito = deposito_pagado(monto: "60", intento: "pi_dev")
    post "/interno/pagos/depositos/#{deposito.id}/devolucion", params: { usuario_id: USUARIO, motivo: "RETURNED" }, as: :json
    assert_response :ok
    assert_equal [ "rechazado", "RETURNED" ], [ response.parsed_body["estado"], response.parsed_body["motivo_fallo"] ]
    # Repetida: no reembolsa otra vez.
    post "/interno/pagos/depositos/#{deposito.id}/devolucion", params: { usuario_id: USUARIO }, as: :json
    assert_response :ok
    assert_equal 1, PasarelaPago.actual.reembolsos.size
    post "/interno/pagos/depositos/#{SecureRandom.uuid}/devolucion", params: { usuario_id: USUARIO }, as: :json
    assert_response :not_found
  end
end
