# /interno/pagos: depósitos y reembolsos de fondos para ms06, por la red backend (inf01
# no publica /interno). ms06 ya validó al usuario (INVERSIONISTA ACTIVO) y los límites
# del custodio; aquí solo se habla con Stripe.
module Interno
  class PagosController < ApplicationController
    rescue_from Ms06Fondos::NoDisponible do |e|
      Rails.logger.warn(e.message)
      error(:service_unavailable, "ms06_no_disponible", "El libro contable no respondió.")
    end

    # POST /interno/pagos/depositos { usuario_id, monto } → 201 { deposito_id, url }
    def crear_deposito
      usuario = usuario_param
      monto = monto_param
      return unless usuario && monto

      deposito, url = Depositos.crear(usuario_id: usuario, monto: monto)
      render json: { deposito_id: deposito.id, url: url }, status: :created
    end

    # GET /interno/pagos/depositos/:id?usuario_id= → estado del depósito (pantalla de regreso).
    def deposito
      usuario = usuario_param
      return unless usuario

      deposito = Deposito.find_by(id: params[:id], usuario_id: usuario) if Uuid.valido?(params[:id].to_s)
      return error(:not_found, "deposito_no_encontrado", "El depósito no existe.") unless deposito

      render json: deposito.como_json
    end

    # POST /interno/pagos/depositos/:id/devolucion { usuario_id, motivo }: ms06 revirtió el
    # depósito (el custodio rechazó la transferencia) y el dinero vuelve a la tarjeta.
    def devolver_deposito
      usuario = usuario_param
      return unless usuario

      deposito = Deposito.find_by(id: params[:id], usuario_id: usuario) if Uuid.valido?(params[:id].to_s)
      return error(:not_found, "deposito_no_encontrado", "El depósito no existe.") unless deposito
      return render(json: deposito.como_json) unless deposito.estado == "pagado"

      Deposito.transaction { Depositos.devolver(deposito, params[:motivo].presence || "RECHAZO_CUSTODIO") }
      render json: deposito.reload.como_json
    end

    # POST /interno/pagos/reembolsos { usuario_id, movimiento_id, monto } → 201
    # { reembolsado, reembolsos }. reembolsado puede ser menor que monto (o 0): el resto lo
    # envía ms06 por el custodio.
    def reembolsar
      usuario = usuario_param
      monto = monto_param
      return unless usuario && monto
      return error(:bad_request, "datos_invalidos", "movimiento_id debe ser un UUID.") unless Uuid.valido?(params[:movimiento_id].to_s)

      render json: Reembolsos.ejecutar(usuario_id: usuario, movimiento_id: params[:movimiento_id].to_s.downcase, monto: monto),
             status: :created
    rescue Reembolsos::Rechazado
      error(:conflict, "reembolso_rechazado", "Stripe no pudo devolver el dinero a la tarjeta.")
    end

    # GET /interno/pagos/reembolsable?usuario_id= → { reembolsable }
    def reembolsable
      usuario = usuario_param
      return unless usuario

      render json: { reembolsable: Reembolsos.reembolsable(usuario).to_f }
    end

    private

    def usuario_param
      usuario = params[:usuario_id].to_s.downcase
      return usuario if Uuid.valido?(usuario)

      error(:bad_request, "datos_invalidos", "usuario_id debe ser un UUID.")
      nil
    end

    def monto_param
      monto = BigDecimal(params[:monto].to_s)
      return monto if monto.positive? && monto <= Depositos::MONTO_MAXIMO && monto == monto.round(2)

      error(:bad_request, "datos_invalidos", "monto debe ser mayor que 0, con hasta 2 decimales.")
      nil
    rescue ArgumentError, TypeError
      error(:bad_request, "datos_invalidos", "monto debe ser un número.")
      nil
    end
  end
end
