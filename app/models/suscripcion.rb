# Suscripción premium de un usuario, reflejo de la suscripción de Stripe.
class Suscripcion < ApplicationRecord
  self.table_name = "suscripciones"

  ESTADOS = %w[pendiente activa pago_fallido cancelada vencida].freeze

  has_many :pagos, dependent: :restrict_with_exception

  validates :usuario_id, presence: true
  validates :plan, inclusion: { in: Planes::CODIGOS }
  validates :estado, inclusion: { in: ESTADOS }

  scope :del_usuario, ->(usuario_id) { where(usuario_id: usuario_id).order(created_at: :desc) }

  # Da acceso premium: Stripe la tiene activa y el periodo pagado no ha terminado.
  def vigente?(ahora = Time.current)
    estado == "activa" && periodo_fin.present? && periodo_fin > ahora
  end

  # Estado que ve el usuario: una activa cuyo periodo ya pasó se muestra vencida.
  def estado_visible(ahora = Time.current)
    estado == "activa" && periodo_fin.present? && periodo_fin <= ahora ? "vencida" : estado
  end

  def plan_catalogo
    Planes.por_codigo(plan)
  end
end
