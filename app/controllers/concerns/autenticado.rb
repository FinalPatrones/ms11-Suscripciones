# Rutas /api/suscripciones: inf01 valida el JWT con ms01 (auth_request) y reenvía
# X-Usuario-Id; nunca deja pasar uno enviado por el cliente.
module Autenticado
  extend ActiveSupport::Concern

  included do
    before_action :exigir_usuario
  end

  private

  def usuario_id = @usuario_id

  def exigir_usuario
    @usuario_id = request.headers["X-Usuario-Id"].to_s.downcase
    error(:unauthorized, "no_autorizado", "Falta el token de autenticación o no es válido.") unless Uuid.valido?(@usuario_id)
  end
end
