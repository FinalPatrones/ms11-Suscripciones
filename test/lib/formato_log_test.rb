# frozen_string_literal: true

require "test_helper"
require "formato_log"

class FormatoLogTest < ActiveSupport::TestCase
  HORA = Time.utc(2026, 11, 14, 0, 15, 43, 193_000)

  test "escribe la hora en UTC, el nivel y el mensaje entre comillas" do
    linea = FormatoLog.new.call("INFO", HORA, nil, %([abc] Processing by "Webhooks"\n))

    assert_equal %(time=2026-11-14T00:15:43.193Z level=INFO msg="[abc] Processing by \\"Webhooks\\""\n), linea
  end

  test "conserva WARN, ERROR, FATAL y DEBUG y lleva lo demás a INFO" do
    formato = FormatoLog.new

    %w[WARN ERROR FATAL DEBUG].each do |nivel|
      assert_includes formato.call(nivel, HORA, nil, "x"), "level=#{nivel} "
    end
    assert_includes formato.call("ANY", HORA, nil, "x"), "level=INFO "
  end

  test "las excepciones y otros objetos se escriben en una línea" do
    formato = FormatoLog.new

    assert_includes formato.call("ERROR", HORA, nil, RuntimeError.new("falló")), %(msg="falló (RuntimeError)")
    assert_includes formato.call("INFO", HORA, nil, { a: 1 }), "msg="
  end

  test "con TaggedLogging las etiquetas quedan dentro del mensaje" do
    salida = StringIO.new
    base = ActiveSupport::Logger.new(salida)
    base.formatter = FormatoLog.new
    logger = ActiveSupport::TaggedLogging.new(base)

    logger.tagged("req-1") { logger.warn("hola") }

    assert_match(/\Atime=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z level=WARN msg="\[req-1\] hola"\n\z/, salida.string)
  end

  test "la línea de Puma usa el mismo formato" do
    assert_equal %(time=2026-11-14T00:15:43.193Z level=INFO msg="* Listening on http://0.0.0.0:3000"\n),
                 FormatoLog.linea("INFO", "* Listening on http://0.0.0.0:3000", HORA)
  end
end
