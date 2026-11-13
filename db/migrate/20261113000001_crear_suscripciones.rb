# Suscripciones (bd_suscripciones). Stripe es la fuente de verdad: estas filas reflejan
# lo que llega por webhook. Un usuario puede tener varias (una vencida y otra nueva).
class CrearSuscripciones < ActiveRecord::Migration[8.1]
  def change
    create_table :suscripciones, id: :uuid do |t|
      t.uuid :usuario_id, null: false, index: true
      t.string :plan, null: false, limit: 10
      t.string :estado, null: false, limit: 20, default: "pendiente"
      t.string :stripe_cliente_id, limit: 64
      t.string :stripe_suscripcion_id, limit: 64, index: { unique: true }
      t.datetime :periodo_fin
      t.boolean :cancelar_al_final, null: false, default: false
      t.datetime :cancelada_en
      # created del último evento de Stripe aplicado: descarta los que llegan tarde.
      t.datetime :stripe_actualizado_en
      t.timestamps
    end
    add_check_constraint :suscripciones, "plan IN ('MENSUAL', 'ANUAL')", name: "suscripciones_plan"
    add_check_constraint :suscripciones,
      "estado IN ('pendiente', 'activa', 'pago_fallido', 'cancelada', 'vencida')", name: "suscripciones_estado"
  end
end
