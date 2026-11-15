require "test_helper"

class AdministracionControllerTest < ActionDispatch::IntegrationTest
  ADMIN = { "X-Usuario-Id" => StripeDatos::USUARIO, "X-Usuario-Roles" => "OFICIAL_CUMPLIMIENTO,ADMINISTRADOR" }.freeze

  test "pide usuario y rol ADMINISTRADOR" do
    get "/suscripciones/admin/estado"
    assert_response :unauthorized
    get "/suscripciones/admin/estado", headers: { "X-Usuario-Id" => StripeDatos::USUARIO, "X-Usuario-Roles" => "INVERSIONISTA" }
    assert_response :forbidden
  end

  test "estado de Stripe y conteo de suscripciones" do
    Suscripcion.create!(usuario_id: StripeDatos::USUARIO, plan: "MENSUAL", estado: "activa", periodo_fin: 1.month.from_now,
                        stripe_suscripcion_id: "sub_a", stripe_cliente_id: "cus_a")
    Suscripcion.create!(usuario_id: SecureRandom.uuid, plan: "ANUAL", estado: "cancelada", periodo_fin: 1.day.ago,
                        stripe_suscripcion_id: "sub_b", stripe_cliente_id: "cus_b")
    get "/suscripciones/admin/estado", headers: ADMIN
    assert_response :ok
    cuerpo = response.parsed_body
    assert_equal "OPERATIVO", cuerpo.dig("pasarela", "estado")
    assert_equal({ "activa" => 1, "cancelada" => 1 }, cuerpo["suscripciones"])
    assert_equal 1, cuerpo["vigentes"]
  end
end
