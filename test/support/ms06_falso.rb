# ms06 para las pruebas: registra lo que ms11 le pide acreditar o revertir.
class Ms06Falso
  attr_reader :acreditados, :reversos
  # caido: lanza NoDisponible. rechazo: código con que ms06 no acredita (LIMITE_OPERACIONES…).
  attr_accessor :caido, :rechazo

  def initialize
    @acreditados = []
    @reversos = []
  end

  def acreditar(deposito)
    raise Ms06Fondos::NoDisponible, "ms06 caído" if caido
    return [ :rechazado, rechazo ] if rechazo

    @acreditados << { deposito_id: deposito.id, usuario_id: deposito.usuario_id, monto: deposito.monto }
    :acreditado
  end

  def revertir(**datos)
    raise Ms06Fondos::NoDisponible, "ms06 caído" if caido

    @reversos << datos
    true
  end
end
