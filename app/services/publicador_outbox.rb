# Lleva el outbox a inf02: vhost /critico, exchange topic acciones.eventos (lo declara
# inf05), clave de enrutamiento = tipo del evento, mensaje persistente y publisher
# confirms. Una fila se marca publicada solo cuando RabbitMQ confirmó el lote; si algo
# falla, el lote se reintenta (entrega al menos una vez; los consumidores deduplican por
# eventId). FOR UPDATE SKIP LOCKED permite más de un publicador sin publicar dos veces.
class PublicadorOutbox
  EXCHANGE = "acciones.eventos".freeze
  LOTE = 50

  class SinConfirmar < StandardError; end

  def initialize(url: ENV["RABBITMQ_URL_CRITICO"], intervalo: 1.0, logger: Rails.logger)
    @url = url
    @intervalo = intervalo
    @logger = logger
    @seguir = true
  end

  def detener = @seguir = false

  # Bucle del proceso ms11-publicador. Reconecta si RabbitMQ o db01 se caen.
  def ejecutar
    raise ArgumentError, "falta RABBITMQ_URL_CRITICO" if @url.blank?

    while @seguir
      begin
        conexion = Bunny.new(@url, automatically_recover: false).tap(&:start)
        canal = conexion.create_channel.tap(&:confirm_select)
        exchange = canal.exchange(EXCHANGE, type: :topic, passive: true)
        @logger.info("Publicador del outbox conectado a inf02 /critico")
        while @seguir
          sleep(@intervalo) if publicar_lote(canal, exchange).zero?
        end
      rescue StandardError => e
        @logger.error("Publicador del outbox: #{e.class}: #{e.message}; reintento en 5 s")
        sleep(5) if @seguir
      ensure
        conexion&.close if conexion&.open?
      end
    end
  end

  # Publica hasta LOTE eventos pendientes. Devuelve cuántos publicó.
  def publicar_lote(canal, exchange)
    EventoOutbox.transaction do
      eventos = EventoOutbox.pendientes.limit(LOTE).lock("FOR UPDATE SKIP LOCKED").to_a
      next 0 if eventos.empty?

      eventos.each do |e|
        exchange.publish(e.payload.to_json, routing_key: e.tipo, message_id: e.id, type: e.tipo,
                         content_type: "application/json", content_encoding: "utf-8", persistent: true)
      end
      raise SinConfirmar, "RabbitMQ no confirmó el lote" unless canal.wait_for_confirms

      EventoOutbox.where(id: eventos.map(&:id)).update_all(publicado_en: Time.current)
      @logger.info("Outbox: #{eventos.size} evento(s) publicados (#{eventos.map(&:tipo).tally.map { |t, n| "#{t}×#{n}" }.join(', ')})")
      eventos.size
    end
  end
end
