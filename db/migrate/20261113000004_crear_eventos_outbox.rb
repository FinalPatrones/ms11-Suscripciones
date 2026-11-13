# Outbox transaccional: el evento se guarda en la misma transacción que el cambio de la
# suscripción y el publicador (rake outbox:publicar) lo lleva a /critico.
class CrearEventosOutbox < ActiveRecord::Migration[8.1]
  def change
    create_table :eventos_outbox, id: :uuid do |t|
      t.string :tipo, null: false, limit: 40
      t.jsonb :payload, null: false
      t.datetime :creado_en, null: false
      t.datetime :publicado_en
    end
    add_index :eventos_outbox, :creado_en, where: "publicado_en IS NULL", name: "eventos_outbox_pendientes"
  end
end
