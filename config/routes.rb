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

  post "webhooks/stripe" => "webhooks#stripe"

  get "docs/openapi.json" => "docs#especificacion"
  get "docs" => "docs#ui"
end
