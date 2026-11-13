class ApplicationController < ActionController::API
  rescue_from PasarelaPago::NoDisponible do |e|
    Rails.logger.warn(e.message)
    error(:bad_gateway, "pasarela_no_disponible", "No fue posible comunicarse con Stripe. Intente de nuevo.")
  end
  rescue_from PasarelaPago::SinConfigurar do |e|
    Rails.logger.error("Stripe sin configurar: #{e.message}")
    error(:service_unavailable, "pasarela_sin_configurar", "Los pagos no están disponibles en este momento.")
  end

  private

  def error(estado, codigo, mensaje)
    render json: { codigo: codigo, mensaje: mensaje }, status: estado
  end
end
