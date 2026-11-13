# Evento de negocio pendiente de publicar en inf02 (/critico, exchange acciones.eventos).
# El cuerpo sigue el sobre común de docs/arquitectura/contratos-eventos.md (§1.2).
class EventoOutbox < ApplicationRecord
  self.table_name = "eventos_outbox"

  VERSION = 1
  PRODUCTOR = "ms11".freeze

  scope :pendientes, -> { where(publicado_en: nil).order(:creado_en) }

  def self.registrar!(tipo, datos, ocurrido_en:)
    id = SecureRandom.uuid
    sobre = { eventId: id, tipo: tipo, version: VERSION, productor: PRODUCTOR, ocurridoEn: ocurrido_en.utc.iso8601(3) }
    create!(id: id, tipo: tipo, payload: sobre.merge(datos), creado_en: Time.current)
  end
end
