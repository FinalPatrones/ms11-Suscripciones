# Idempotencia del webhook: cada evento de Stripe (evt_…) se procesa una sola vez.
class CrearEventosStripe < ActiveRecord::Migration[8.1]
  def change
    create_table :eventos_stripe, id: false do |t|
      t.string :stripe_evento_id, null: false, limit: 64, primary_key: true
      t.string :tipo, null: false, limit: 80
      t.datetime :recibido_en, null: false
    end
  end
end
