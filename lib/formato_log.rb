# frozen_string_literal: true

require "logger"
require "time"

# Formato de los logs de ms11 en db15: logfmt de una línea con la hora en UTC.
#
#   time=2026-11-14T00:15:43.193Z level=INFO msg="[req-id] Processing by WebhooksController#stripe"
#
# Es el mismo formato que `slog` de Go (ms03, ms13), así que ms14 lo normaliza sin una
# regla propia. Antes Rails escribía solo "[req-id] mensaje", sin hora, y ms14 descartaba
# todas las líneas (AUD-211).
class FormatoLog < ::Logger::Formatter
  NIVELES = { "WARN" => "WARN", "ERROR" => "ERROR", "FATAL" => "FATAL", "DEBUG" => "DEBUG" }.freeze

  def self.linea(nivel, mensaje, hora = Time.now)
    "time=#{hora.utc.iso8601(3)} level=#{NIVELES.fetch(nivel.to_s, 'INFO')} msg=#{mensaje.to_s.chomp.inspect}\n"
  end

  def call(severity, time, _progname, msg)
    self.class.linea(severity, texto(msg), time)
  end

  private

  def texto(msg)
    case msg
    when ::String then msg
    when ::Exception then "#{msg.message} (#{msg.class})"
    else msg.inspect
    end
  end
end
