# Catálogo de planes premium (HU-44 · RF-16): USD 12 al mes o USD 120 al año.
module Planes
  Plan = Data.define(:id, :codigo, :nombre, :intervalo, :intervalo_stripe, :monto, :moneda) do
    def centavos = (monto * 100).to_i

    def como_json
      { id: id, nombre: nombre, intervalo: intervalo, precio: { monto: monto.to_f, moneda: moneda } }
    end
  end

  CATALOGO = [
    Plan.new(id: "plan_mensual", codigo: "MENSUAL", nombre: "Premium Mensual", intervalo: "mensual",
             intervalo_stripe: "month", monto: BigDecimal("12.00"), moneda: "USD"),
    Plan.new(id: "plan_anual", codigo: "ANUAL", nombre: "Premium Anual", intervalo: "anual",
             intervalo_stripe: "year", monto: BigDecimal("120.00"), moneda: "USD")
  ].freeze
  CODIGOS = CATALOGO.map(&:codigo).freeze

  def self.por_id(id) = CATALOGO.find { |p| p.id == id }
  def self.por_codigo(codigo) = CATALOGO.find { |p| p.codigo == codigo }
  def self.por_intervalo_stripe(intervalo) = CATALOGO.find { |p| p.intervalo_stripe == intervalo }
end
