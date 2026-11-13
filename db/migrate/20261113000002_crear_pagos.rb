# Un pago por factura de Stripe; se actualiza con cada intento de cobro.
class CrearPagos < ActiveRecord::Migration[8.1]
  def change
    create_table :pagos, id: :uuid do |t|
      t.references :suscripcion, type: :uuid, null: false, foreign_key: { to_table: :suscripciones }
      t.string :stripe_factura_id, null: false, limit: 64, index: { unique: true }
      t.decimal :monto, precision: 10, scale: 2, null: false
      t.string :moneda, null: false, limit: 3
      t.string :estado, null: false, limit: 12
      t.integer :intento, null: false, default: 1
      t.datetime :proximo_intento
      t.datetime :fecha, null: false
      t.timestamps
    end
    add_index :pagos, %i[suscripcion_id fecha]
    add_check_constraint :pagos, "estado IN ('pagado', 'fallido')", name: "pagos_estado"
  end
end
