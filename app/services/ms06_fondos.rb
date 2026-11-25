require "net/http"

# Puerto hacia ms06 (libro contable), por la red backend (/interno, sin JWT): acreditar
# un depósito que Stripe confirmó y revertir un depósito o un retiro. ms06 es idempotente
# por la referencia, así que un reintento del webhook no mueve dinero dos veces.
module Ms06Fondos
  # ms06 no respondió o falló: el webhook responde 503 y Stripe lo reintenta.
  class NoDisponible < StandardError; end

  class << self
    attr_writer :actual

    def actual
      @actual ||= Cliente.new(ENV.fetch("MS06_URL", "http://ms06:8080"))
    end
  end

  class Cliente
    TIEMPO = 5 # segundos

    def initialize(base)
      @base = URI(base)
    end

    # Devuelve :acreditado, o [:rechazado, codigo] si ms06 no lo acepta (p. ej.
    # LIMITE_OPERACIONES: ya hubo un depósito hoy y Alpaca no aceptaría otro).
    def acreditar(deposito)
      respuesta = post("/interno/fondos/depositos",
                       { depositoId: deposito.id, usuarioId: deposito.usuario_id, monto: deposito.monto.to_s("F") })
      case respuesta.code.to_i
      when 200..299 then :acreditado
      when 409, 422 then [ :rechazado, codigo(respuesta) || "RECHAZADO" ]
      else raise NoDisponible, "ms06 respondió #{respuesta.code} al acreditar #{deposito.id}"
      end
    end

    # tipo: "DEPOSITO" (con deposito_id) o "RETIRO" (con movimiento_id). Devuelve false si
    # ms06 no lo acepta (no hay nada que revertir): no tiene sentido que Stripe reintente.
    def revertir(referencia:, usuario_id:, tipo:, monto:, motivo:, deposito_id: nil, movimiento_id: nil)
      respuesta = post("/interno/fondos/reversos",
                       { referencia: referencia, usuarioId: usuario_id, tipo: tipo, monto: monto.to_s("F"),
                         motivo: motivo, depositoId: deposito_id, movimientoId: movimiento_id }.compact)
      return true if respuesta.code.to_i.between?(200, 299)
      raise NoDisponible, "ms06 respondió #{respuesta.code} al revertir #{referencia}" if respuesta.code.to_i >= 500

      Rails.logger.error("ms06 rechazó el reverso #{referencia} (#{respuesta.code}): #{respuesta.body.to_s[0, 300]}")
      false
    end

    private

    def post(ruta, cuerpo)
      http = Net::HTTP.new(@base.host, @base.port)
      http.use_ssl = @base.scheme == "https"
      http.open_timeout = TIEMPO
      http.read_timeout = TIEMPO
      peticion = Net::HTTP::Post.new(ruta, "Content-Type" => "application/json", "Accept" => "application/json")
      peticion.body = cuerpo.to_json
      http.request(peticion)
    rescue StandardError => e
      raise NoDisponible, "ms06 no responde (#{e.class.name})"
    end

    def codigo(respuesta)
      JSON.parse(respuesta.body.to_s)["codigo"]
    rescue JSON::ParserError
      nil
    end
  end
end
