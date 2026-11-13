require "test_helper"

class DocsControllerTest < ActionDispatch::IntegrationTest
  test "especificación OpenAPI y Swagger UI sin JWT" do
    get "/docs/openapi.json"
    assert_response :ok
    assert_includes response.parsed_body["paths"].keys, "/webhooks/stripe"
    get "/docs"
    assert_response :ok
    assert_includes response.body, 'url: "openapi.json"'
  end
end
