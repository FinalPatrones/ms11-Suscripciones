module Uuid
  FORMATO = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

  def self.valido?(valor) = valor.is_a?(String) && FORMATO.match?(valor)
end
