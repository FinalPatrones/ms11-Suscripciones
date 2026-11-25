Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  scope "suscripciones", controller: :suscripciones do
    get "planes"
    post "checkout"
    get "me"
    post "me/cancelar", action: :cancelar
    post "portal"
    get "me/pagos", action: :pagos
  end

  # Bajo /suscripciones para usar la ruta /api/suscripciones que ya tiene inf01.
  get "suscripciones/admin/estado" => "administracion#estado"

  post "webhooks/stripe" => "webhooks#stripe"

  # Depósitos y reembolsos de fondos (ms06, red backend). inf01 no publica /interno.
  scope "interno/pagos", module: "interno", controller: :pagos do
    post "depositos", action: :crear_deposito
    get "depositos/:id", action: :deposito
    post "depositos/:id/devolucion", action: :devolver_deposito
    post "reembolsos", action: :reembolsar
    get "reembolsable", action: :reembolsable
  end

  get "docs/openapi.json" => "docs#especificacion"
  get "docs" => "docs#ui"
end
