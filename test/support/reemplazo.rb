# Reemplaza un método de clase mientras corre el bloque (minitest 6 ya no trae
# minitest/mock). valor puede ser un objeto o un lambda que recibe los argumentos.
module Reemplazo
  def reemplazar(objeto, metodo, valor)
    original = objeto.method(metodo)
    objeto.define_singleton_method(metodo) { |*args, **kw| valor.respond_to?(:call) ? valor.call(*args, **kw) : valor }
    yield
  ensure
    objeto.define_singleton_method(metodo, original)
  end
end
