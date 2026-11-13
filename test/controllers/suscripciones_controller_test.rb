require "test_helper"

class SuscripcionesControllerTest < ActionDispatch::IntegrationTest
  CABECERAS = { "X-Usuario-Id" => StripeDatos::USUARIO, "X-Usuario-Roles" => "INVERSIONISTA" }.freeze

  def activa(fin: 1.month.from_now, cancelar: false, usuario: USUARIO, cliente: "cus_1")
    Suscripcion.create!(usuario_id: usuario, plan: "MENSUAL", estado: "activa", periodo_fin: fin,
                        cancelar_al_final: cancelar, stripe_suscripcion_id: "sub_#{SecureRandom.hex(3)}",
                        stripe_cliente_id: cliente)
  end

  test "sin X-Usuario-Id válido responde 401" do
    get "/suscripciones/planes"
    assert_response :unauthorized
    assert_equal "no_autorizado", response.parsed_body["codigo"]
    get "/suscripciones/me", headers: { "X-Usuario-Id" => "1 OR 1=1" }
    assert_response :unauthorized
  end

  test "planes del catálogo" do
    get "/suscripciones/planes", headers: CABECERAS
    assert_response :ok
    assert_equal [ [ "plan_mensual", "mensual", 12.0 ], [ "plan_anual", "anual", 120.0 ] ],
                 response.parsed_body["planes"].map { |p| [ p["id"], p["intervalo"], p.dig("precio", "monto") ] }
  end

  test "checkout crea la sesión con las URLs de la aplicación" do
    post "/suscripciones/checkout", params: { plan_id: "plan_anual" }, headers: CABECERAS, as: :json
    assert_response :created
    assert_match %r{\Ahttps://checkout\.stripe\.com/}, response.parsed_body["url"]
    datos = PasarelaPago.actual.checkouts.sole
    assert_equal [ USUARIO, "ANUAL", nil ], [ datos[:usuario_id], datos[:plan].codigo, datos[:cliente_id] ]
    assert_equal "https://accionesud.online/app/perfil?suscripcion=exito", datos[:exito_url]
  end

  test "checkout acepta URLs propias y rechaza las ajenas, el plan inválido y una suscripción vigente" do
    post "/suscripciones/checkout", headers: CABECERAS, as: :json,
         params: { plan_id: "plan_mensual", success_url: "https://accionesud.online/app/x", cancel_url: "https://accionesud.online/app/y" }
    assert_response :created
    [ { plan_id: "plan_oro" }, { plan_id: "plan_mensual", success_url: "https://evil.example/robar" },
      { plan_id: "plan_mensual", cancel_url: "javascript:alert(1)" },
      { plan_id: "plan_mensual", success_url: "http://[::1" } ].each do |params|
      post "/suscripciones/checkout", params: params, headers: CABECERAS, as: :json
      assert_response :bad_request
    end
    activa
    post "/suscripciones/checkout", params: { plan_id: "plan_mensual" }, headers: CABECERAS, as: :json
    assert_response :conflict
  end

  test "checkout reutiliza el cliente de Stripe y Stripe caído da 502" do
    activa(fin: 1.day.ago, cliente: "cus_viejo")
    post "/suscripciones/checkout", params: { plan_id: "plan_mensual" }, headers: CABECERAS, as: :json
    assert_equal "cus_viejo", PasarelaPago.actual.checkouts.sole[:cliente_id]
    PasarelaPago.actual.fallar = true
    post "/suscripciones/checkout", params: { plan_id: "plan_mensual" }, headers: CABECERAS, as: :json
    assert_response :bad_gateway
  end

  test "sin la llave de Stripe responde 503" do
    PasarelaPago.actual = Pasarelas::Stripe.new(clave: nil, secreto_webhook: nil)
    post "/suscripciones/portal", headers: CABECERAS, as: :json
    assert_response :not_found
    activa
    post "/suscripciones/portal", headers: CABECERAS, as: :json
    assert_response :service_unavailable
  end

  test "estado de la suscripción" do
    get "/suscripciones/me", headers: CABECERAS
    assert_response :not_found
    activa(usuario: OTRO)
    s = activa(fin: 1.minute.ago)
    get "/suscripciones/me", headers: CABECERAS
    assert_response :ok
    assert_equal [ s.id, "vencida", "plan_mensual", false ],
                 response.parsed_body.values_at("id", "estado", "plan_id", "renovacion_automatica")
  end

  test "cancelar la renovación" do
    post "/suscripciones/me/cancelar", headers: CABECERAS
    assert_response :not_found
    s = activa
    PasarelaPago.actual.suscripcion_cancelada =
      Pasarelas::Normalizar.suscripcion(sub_stripe(id: s.stripe_suscripcion_id, cancelar: true, fin: s.periodo_fin))
    post "/suscripciones/me/cancelar", headers: CABECERAS
    assert_response :ok
    assert_equal [ "activa", false ], response.parsed_body.values_at("estado", "renovacion_automatica")
    assert_equal [ s.stripe_suscripcion_id ], PasarelaPago.actual.cancelaciones
    assert eventos_publicados("SuscripcionCancelada").sole["cancelarAlFinal"]
    post "/suscripciones/me/cancelar", headers: CABECERAS
    assert_response :conflict
  end

  test "portal de cliente" do
    activa(fin: 1.day.ago)
    post "/suscripciones/portal", params: { return_url: "https://accionesud.online/app/perfil" }, headers: CABECERAS, as: :json
    assert_response :created
    assert_equal "cus_1", PasarelaPago.actual.portales.sole[:cliente_id]
    post "/suscripciones/portal", params: { return_url: "https://otro.example" }, headers: CABECERAS, as: :json
    assert_response :bad_request
  end

  test "historial de pagos paginado" do
    s = activa
    otro = activa(usuario: OTRO)
    5.times do |i|
      Pago.create!(suscripcion: s, stripe_factura_id: "in_#{i}", monto: 12, moneda: "USD", estado: "pagado", fecha: INICIO + i.days)
    end
    Pago.create!(suscripcion: otro, stripe_factura_id: "in_x", monto: 12, moneda: "USD", estado: "pagado", fecha: INICIO)
    get "/suscripciones/me/pagos", params: { limit: 2 }, headers: CABECERAS
    primera = response.parsed_body
    assert_equal %w[in_4 in_3], primera["pagos"].map { |p| p["stripe_invoice_id"] }
    assert_equal 12.0, primera["pagos"].first["monto"]
    get "/suscripciones/me/pagos", params: { limit: 2, cursor: primera["siguiente_cursor"] }, headers: CABECERAS
    get "/suscripciones/me/pagos", params: { limit: 2, cursor: response.parsed_body["siguiente_cursor"] }, headers: CABECERAS
    assert_equal [ %w[in_0], nil ], [ response.parsed_body["pagos"].map { |p| p["stripe_invoice_id"] }, response.parsed_body["siguiente_cursor"] ]
    [ { limit: 0 }, { limit: 101 }, { limit: "x" }, { cursor: "x" }, { cursor: SecureRandom.uuid } ].each do |params|
      get "/suscripciones/me/pagos", params: params, headers: CABECERAS
      assert_response :bad_request
    end
  end
end
