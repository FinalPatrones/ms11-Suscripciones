# Depósito de fondos pagado con Stripe Checkout. ms06 acredita el saldo cuando ms11 le
# avisa que Stripe confirmó el pago; aquí solo vive el lado de Stripe.
class Deposito < ApplicationRecord
  self.table_name = "depositos"

  ESTADOS = %w[pendiente pagado fallido vencido rechazado].freeze

  has_many :reembolsos, dependent: :restrict_with_exception

  validates :usuario_id, presence: true
  validates :monto, numericality: { greater_than: 0 }
  validates :estado, inclusion: { in: ESTADOS }

  scope :del_usuario, ->(usuario_id) { where(usuario_id: usuario_id) }
  # Los que todavía se pueden reembolsar, del más nuevo al más viejo.
  scope :reembolsables, -> { where(estado: "pagado").where.not(payment_intent_id: nil).order(pagado_en: :desc, id: :desc) }

  # Lo que aún se puede devolver a la tarjeta.
  def disponible
    [ monto - reembolsado - reembolsado_externo - disputado, 0 ].max
  end

  def como_json
    { deposito_id: id, estado: estado, monto: monto.to_f, moneda: moneda, motivo_fallo: motivo_fallo,
      pagado_en: pagado_en&.utc&.iso8601 }
  end
end
