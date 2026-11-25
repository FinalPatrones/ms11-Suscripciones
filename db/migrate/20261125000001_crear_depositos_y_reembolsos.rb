# Depósitos de fondos pagados con Stripe Checkout (mode=payment) y reembolsos de los
# retiros. ms06 es el libro contable: ms11 solo guarda el lado de Stripe.
class CrearDepositosYReembolsos < ActiveRecord::Migration[8.1]
  def change
    create_table :depositos, id: :uuid do |t|
      t.uuid :usuario_id, null: false, index: true
      t.decimal :monto, precision: 12, scale: 2, null: false
      t.string :moneda, null: false, limit: 3, default: "USD"
      t.string :estado, null: false, limit: 12, default: "pendiente"
      t.string :checkout_session_id, limit: 80, index: { unique: true }
      t.string :payment_intent_id, limit: 64, index: { unique: true }
      # Motivo de Stripe del último intento fallido (card_declined, insufficient_funds…) o
      # el código de ms06 si rechazó acreditarlo (LIMITE_DIARIO…).
      t.string :motivo_fallo, limit: 60
      # Lo devuelto por retiros, por reembolsos hechos desde el Dashboard y por contracargos.
      t.decimal :reembolsado, precision: 12, scale: 2, null: false, default: 0
      t.decimal :reembolsado_externo, precision: 12, scale: 2, null: false, default: 0
      t.decimal :disputado, precision: 12, scale: 2, null: false, default: 0
      t.datetime :pagado_en
      t.timestamps
    end
    add_check_constraint :depositos, "estado IN ('pendiente', 'pagado', 'fallido', 'vencido', 'rechazado')",
                         name: "depositos_estado"
    add_check_constraint :depositos, "monto > 0", name: "depositos_monto"

    create_table :reembolsos, id: :uuid do |t|
      t.references :deposito, type: :uuid, null: false, foreign_key: { to_table: :depositos }
      # Movimiento RETIRO de ms06 que originó el reembolso (null si fue por rechazo del depósito).
      t.uuid :retiro_movimiento_id, index: true
      t.string :stripe_refund_id, limit: 64, index: { unique: true }
      t.decimal :monto, precision: 12, scale: 2, null: false
      t.string :estado, null: false, limit: 12, default: "pendiente"
      t.timestamps
    end
    add_check_constraint :reembolsos, "estado IN ('pendiente', 'exitoso', 'fallido')", name: "reembolsos_estado"
  end
end
