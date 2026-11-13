# POST /webhooks/stripe: sin JWT; solo se acepta un cuerpo firmado por Stripe
# (cabecera Stripe-Signature con STRIPE_WEBHOOK_SECRET). Responde 200 también a un
# evento repetido o que ms11 no usa, para que Stripe no lo reintente.
class WebhooksController < ApplicationController
  def stripe
    evento = PasarelaPago.actual.verificar_evento(request.raw_post, request.headers["Stripe-Signature"])
    resultado = ProcesadorWebhook.procesar(evento)
    Rails.logger.info("Webhook Stripe #{evento[:id]} #{evento[:tipo]}: #{resultado}")
    render json: { recibido: true }
  rescue PasarelaPago::FirmaInvalida => e
    Rails.logger.warn("Webhook Stripe con firma inválida desde #{request.remote_ip}: #{e.message}")
    error(:unauthorized, "firma_invalida", "Firma de Stripe inválida o ausente.")
  rescue PasarelaPago::EventoInvalido
    error(:bad_request, "evento_invalido", "Cuerpo del evento inválido o mal formado.")
  end
end
