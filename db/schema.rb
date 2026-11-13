# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_11_13_000004) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "eventos_outbox", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "tipo", limit: 40, null: false
    t.jsonb "payload", null: false
    t.datetime "creado_en", null: false
    t.datetime "publicado_en"
    t.index ["creado_en"], name: "eventos_outbox_pendientes", where: "(publicado_en IS NULL)"
  end

  create_table "eventos_stripe", primary_key: "stripe_evento_id", id: { type: :string, limit: 64 }, force: :cascade do |t|
    t.string "tipo", limit: 80, null: false
    t.datetime "recibido_en", null: false
  end

  create_table "pagos", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "suscripcion_id", null: false
    t.string "stripe_factura_id", limit: 64, null: false
    t.decimal "monto", precision: 10, scale: 2, null: false
    t.string "moneda", limit: 3, null: false
    t.string "estado", limit: 12, null: false
    t.integer "intento", default: 1, null: false
    t.datetime "proximo_intento"
    t.datetime "fecha", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["stripe_factura_id"], name: "index_pagos_on_stripe_factura_id", unique: true
    t.index ["suscripcion_id", "fecha"], name: "index_pagos_on_suscripcion_id_and_fecha"
    t.index ["suscripcion_id"], name: "index_pagos_on_suscripcion_id"
    t.check_constraint "estado::text = ANY (ARRAY['pagado'::character varying, 'fallido'::character varying]::text[])", name: "pagos_estado"
  end

  create_table "suscripciones", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "usuario_id", null: false
    t.string "plan", limit: 10, null: false
    t.string "estado", limit: 20, default: "pendiente", null: false
    t.string "stripe_cliente_id", limit: 64
    t.string "stripe_suscripcion_id", limit: 64
    t.datetime "periodo_fin"
    t.boolean "cancelar_al_final", default: false, null: false
    t.datetime "cancelada_en"
    t.datetime "stripe_actualizado_en"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["stripe_suscripcion_id"], name: "index_suscripciones_on_stripe_suscripcion_id", unique: true
    t.index ["usuario_id"], name: "index_suscripciones_on_usuario_id"
    t.check_constraint "estado::text = ANY (ARRAY['pendiente'::character varying, 'activa'::character varying, 'pago_fallido'::character varying, 'cancelada'::character varying, 'vencida'::character varying]::text[])", name: "suscripciones_estado"
    t.check_constraint "plan::text = ANY (ARRAY['MENSUAL'::character varying, 'ANUAL'::character varying]::text[])", name: "suscripciones_plan"
  end

  add_foreign_key "pagos", "suscripciones", column: "suscripcion_id"
end
