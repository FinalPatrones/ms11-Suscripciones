require "test_helper"

class PublicadorOutboxTest < ActiveSupport::TestCase
  class Canal
    attr_accessor :confirma

    def initialize = @confirma = true
    def wait_for_confirms = confirma
  end

  class Exchange
    attr_reader :mensajes

    def initialize = @mensajes = []
    def publish(cuerpo, **propiedades) = @mensajes << [ JSON.parse(cuerpo), propiedades ]
  end

  setup do
    @canal = Canal.new
    @exchange = Exchange.new
    @publicador = PublicadorOutbox.new(url: "amqp://x", logger: Logger.new(nil))
    EventoOutbox.registrar!("SuscripcionActivada", { usuarioId: USUARIO, plan: "MENSUAL" }, ocurrido_en: INICIO)
  end

  test "publica con las propiedades AMQP del contrato y marca el evento" do
    assert_equal 1, @publicador.publicar_lote(@canal, @exchange)
    cuerpo, propiedades = @exchange.mensajes.sole
    evento = EventoOutbox.sole
    assert_equal [ evento.id, "SuscripcionActivada", "2026-11-12T15:00:00.000Z", USUARIO ],
                 cuerpo.values_at("eventId", "tipo", "ocurridoEn", "usuarioId")
    assert_equal [ "SuscripcionActivada", evento.id, "application/json", true ],
                 propiedades.values_at(:routing_key, :message_id, :content_type, :persistent)
    assert evento.publicado_en
    assert_equal 0, @publicador.publicar_lote(@canal, @exchange)
  end

  test "sin confirmación de RabbitMQ el evento queda pendiente" do
    @canal.confirma = false
    assert_raises(PublicadorOutbox::SinConfirmar) { @publicador.publicar_lote(@canal, @exchange) }
    assert_nil EventoOutbox.sole.publicado_en
  end

  test "sin URL de RabbitMQ no arranca" do
    assert_raises(ArgumentError) { PublicadorOutbox.new(url: nil).ejecutar }
  end

  test "el bucle reintenta cuando RabbitMQ no responde y se detiene" do
    publicador = PublicadorOutbox.new(url: "amqp://x", logger: Logger.new(nil))
    intentos = 0
    falla = ->(*) { intentos += 1; publicador.detener; raise IOError, "inf02 caído" }
    reemplazar(Bunny, :new, falla) { publicador.ejecutar }
    assert_equal 1, intentos
  end
end
