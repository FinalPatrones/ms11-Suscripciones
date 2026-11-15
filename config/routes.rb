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

  get "docs/openapi.json" => "docs#especificacion"
  get "docs" => "docs#ui"
end
