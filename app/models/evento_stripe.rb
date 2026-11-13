# Evento de Stripe ya procesado (idempotencia del webhook).
class EventoStripe < ApplicationRecord
  self.table_name = "eventos_stripe"
  self.primary_key = "stripe_evento_id"
end
