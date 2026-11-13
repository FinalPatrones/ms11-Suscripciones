# /suscripciones (público como /api/suscripciones, JWT): planes, checkout, estado,
# cancelación, portal de cliente e historial de pagos (HU-44 · RF-16 · CU-07).
class SuscripcionesController < ApplicationController
  include Autenticado

  LIMITE_PAGOS = 1..100

  def planes
    render json: { planes: Planes::CATALOGO.map(&:como_json) }
  end

  def checkout
    plan = Planes.por_id(params[:plan_id].to_s)
    return error(:bad_request, "plan_invalido", "plan_id debe ser plan_mensual o plan_anual.") unless plan
    if suscripciones.any?(&:vigente?)
      return error(:conflict, "suscripcion_vigente", "Ya tiene una suscripción premium vigente.")
    end

    exito = url_propia(params[:success_url], "#{Rails.configuration.x.app_url}/app/perfil?suscripcion=exito")
    cancelar = url_propia(params[:cancel_url], "#{Rails.configuration.x.app_url}/app/perfil?suscripcion=cancelada")
    return error(:bad_request, "url_invalida", "success_url y cancel_url deben ser de #{Rails.configuration.x.app_url}.") unless exito && cancelar

    sesion = PasarelaPago.actual.crear_checkout(usuario_id: usuario_id, plan: plan, exito_url: exito, cancelar_url: cancelar,
                                                cliente_id: suscripciones.map(&:stripe_cliente_id).compact.first)
    render json: { checkout_session_id: sesion[:id], url: sesion[:url] }, status: :created
  end

  def me
    s = suscripciones.first
    return error(:not_found, "sin_suscripcion", "El usuario no tiene suscripción.") unless s

    render json: suscripcion_json(s)
  end

  def cancelar
    s = suscripciones.find(&:vigente?)
    return error(:not_found, "sin_suscripcion", "El usuario no tiene suscripción activa.") unless s
    return error(:conflict, "ya_cancelada", "La renovación ya estaba cancelada.") if s.cancelar_al_final

    externa = PasarelaPago.actual.cancelar_al_final(s.stripe_suscripcion_id)
    render json: suscripcion_json(Sincronizador.aplicar_suscripcion(externa, ocurrido_en: Time.current) || s.reload)
  end

  def portal
    cliente = suscripciones.map(&:stripe_cliente_id).compact.first
    return error(:not_found, "sin_cliente", "El usuario no tiene cliente asociado en Stripe.") unless cliente

    retorno = url_propia(params[:return_url], "#{Rails.configuration.x.app_url}/app/perfil")
    return error(:bad_request, "url_invalida", "return_url debe ser de #{Rails.configuration.x.app_url}.") unless retorno

    render json: { url: PasarelaPago.actual.crear_portal(cliente_id: cliente, retorno_url: retorno) }, status: :created
  end

  def pagos
    limite = Integer(params.fetch(:limit, 20), exception: false)
    return error(:bad_request, "limite_invalido", "limit debe estar entre 1 y 100.") unless LIMITE_PAGOS.cover?(limite)

    consulta = Pago.joins(:suscripcion).where(suscripciones: { usuario_id: usuario_id }).order(fecha: :desc, id: :desc)
    if params[:cursor].present?
      ultimo = consulta.find_by(id: params[:cursor]) if Uuid.valido?(params[:cursor])
      return error(:bad_request, "cursor_invalido", "cursor no corresponde a un pago.") unless ultimo

      consulta = consulta.where("(pagos.fecha, pagos.id) < (?, ?)", ultimo.fecha, ultimo.id)
    end
    pagina = consulta.limit(limite + 1).to_a
    siguiente = pagina.size > limite ? pagina[limite - 1].id : nil
    render json: { pagos: pagina.first(limite).map { |p| pago_json(p) }, siguiente_cursor: siguiente }
  end

  private

  def suscripciones = @suscripciones ||= Suscripcion.del_usuario(usuario_id).to_a

  # Evita redirecciones abiertas: solo URLs de la propia aplicación (APP_URL).
  def url_propia(valor, por_defecto)
    return por_defecto if valor.blank?

    base = URI.parse(Rails.configuration.x.app_url)
    uri = URI.parse(valor.to_s)
    uri.is_a?(URI::HTTP) && uri.scheme == base.scheme && uri.host == base.host && uri.port == base.port ? uri.to_s : nil
  rescue URI::InvalidURIError
    nil
  end

  def suscripcion_json(s)
    plan = s.plan_catalogo
    { id: s.id, estado: s.estado_visible, plan_id: plan.id, intervalo: plan.intervalo,
      renovacion_automatica: s.vigente? && !s.cancelar_al_final,
      periodo_fin: s.periodo_fin&.utc&.iso8601, cancelada_en: s.cancelada_en&.utc&.iso8601 }
  end

  def pago_json(p)
    { id: p.id, monto: p.monto.to_f, moneda: p.moneda, estado: p.estado, fecha: p.fecha.utc.iso8601,
      stripe_invoice_id: p.stripe_factura_id }
  end
end
