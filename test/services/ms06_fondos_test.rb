require "test_helper"

class Ms06FondosTest < ActiveSupport::TestCase
  Respuesta = Struct.new(:code, :body)

  # Net::HTTP de mentira: guarda la petición y devuelve la respuesta dada (o lanza).
  class HttpFalso
    attr_accessor :use_ssl, :open_timeout, :read_timeout
    attr_reader :peticiones

    def initialize(respuesta)
      @respuesta = respuesta
      @peticiones = []
    end

    def request(peticion)
      raise @respuesta if @respuesta.is_a?(Exception)

      @peticiones << peticion
      @respuesta
    end
  end

  def con(respuesta)
    http = HttpFalso.new(respuesta)
    reemplazar(Net::HTTP, :new, ->(*) { http }) { yield Ms06Fondos::Cliente.new("http://ms06:8080"), http }
  end

  DEPOSITO = "dddddddd-1111-4222-8333-444444444444".freeze

  def deposito = Deposito.new(id: DEPOSITO, usuario_id: USUARIO, monto: BigDecimal("12.5"))

  test "acreditar envía el depósito y entiende 2xx, 409 y fallas" do
    con(Respuesta.new("201", "{}")) do |cliente, http|
      assert_equal :acreditado, cliente.acreditar(deposito)
      peticion = http.peticiones.first
      assert_equal "/interno/fondos/depositos", peticion.path
      assert_equal({ "depositoId" => DEPOSITO, "usuarioId" => USUARIO, "monto" => "12.5" }, JSON.parse(peticion.body))
    end
    con(Respuesta.new("409", { codigo: "LIMITE_OPERACIONES" }.to_json)) do |cliente, _|
      assert_equal [ :rechazado, "LIMITE_OPERACIONES" ], cliente.acreditar(deposito)
    end
    con(Respuesta.new("422", "no json")) { |cliente, _| assert_equal [ :rechazado, "RECHAZADO" ], cliente.acreditar(deposito) }
    con(Respuesta.new("500", "")) { |cliente, _| assert_raises(Ms06Fondos::NoDisponible) { cliente.acreditar(deposito) } }
    con(Errno::ECONNREFUSED.new) { |cliente, _| assert_raises(Ms06Fondos::NoDisponible) { cliente.acreditar(deposito) } }
  end

  test "revertir: 2xx es true, 4xx es false (sin reintento) y 5xx lanza" do
    datos = { referencia: "R", usuario_id: USUARIO, tipo: "RETIRO", monto: BigDecimal("3"), motivo: "m", movimiento_id: "m1" }
    con(Respuesta.new("200", "{}")) do |cliente, http|
      assert cliente.revertir(**datos)
      assert_equal({ "referencia" => "R", "usuarioId" => USUARIO, "tipo" => "RETIRO", "monto" => "3.0", "motivo" => "m",
                     "movimientoId" => "m1" }, JSON.parse(http.peticiones.first.body))
    end
    con(Respuesta.new("404", "{}")) { |cliente, _| assert_not cliente.revertir(**datos) }
    con(Respuesta.new("503", "")) { |cliente, _| assert_raises(Ms06Fondos::NoDisponible) { cliente.revertir(**datos) } }
  end

  test "por defecto apunta a ms06 en la red backend" do
    Ms06Fondos.actual = nil
    assert_kind_of Ms06Fondos::Cliente, Ms06Fondos.actual
  end
end
