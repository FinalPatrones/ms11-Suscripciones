# GET /suscripciones/admin/estado (público como /api/suscripciones/admin/estado): estado de
# Stripe (ext07) y de las suscripciones para la administración (UI-ADM-08). Solo el rol
# ADMINISTRADOR, que inf01 pasa en X-Usuario-Roles.
class AdministracionController < ApplicationController
  include Autenticado

  before_action :exigir_administrador

  def estado
    render json: {
      pasarela: PasarelaPago.actual.estado,
      suscripciones: Suscripcion.group(:estado).count,
      vigentes: Suscripcion.where(estado: "activa").where("periodo_fin > ?", Time.current).count,
      ultimo_evento_stripe: EventoStripe.maximum(:recibido_en),
      consultado_en: Time.current
    }
  end

  private

  def exigir_administrador
    roles = request.headers["X-Usuario-Roles"].to_s.split(",").map(&:strip)
    error(:forbidden, "prohibido", "Solo el administrador.") unless roles.include?("ADMINISTRADOR")
  end
end
