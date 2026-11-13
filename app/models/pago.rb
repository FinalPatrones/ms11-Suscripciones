# Cobro de una factura de Stripe (pagado o fallido, con el número de intento).
class Pago < ApplicationRecord
  self.table_name = "pagos"

  belongs_to :suscripcion

  validates :stripe_factura_id, presence: true
  validates :estado, inclusion: { in: %w[pagado fallido] }
end
