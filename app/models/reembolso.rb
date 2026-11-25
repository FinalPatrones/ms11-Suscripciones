# Reembolso de Stripe sobre un depósito: parte de un retiro de ms06 o la devolución de
# un depósito que ms06 no pudo acreditar.
class Reembolso < ApplicationRecord
  self.table_name = "reembolsos"

  ESTADOS = %w[pendiente exitoso fallido].freeze

  belongs_to :deposito

  validates :monto, numericality: { greater_than: 0 }
  validates :estado, inclusion: { in: ESTADOS }

  scope :vigentes, -> { where.not(estado: "fallido") }
end
