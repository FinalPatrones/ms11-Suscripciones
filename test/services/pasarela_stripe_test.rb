require "test_helper"

class PasarelaStripeTest < ActiveSupport::TestCase
  SECRETO = "whsec_prueba".freeze

  setup { @pasarela = Pasarelas::Stripe.new(clave: "sk_test_x", secreto_webhook: SECRETO) }

  def firmar(cuerpo, secreto: SECRETO, en: Time.now)
    firma = Stripe::Webhook::Signature.compute_signature(en, cuerpo, secreto)
    Stripe::Webhook::Signature.generate_header(en, firma)
  end

  test "verifica la firma real de Stripe y devuelve el evento" do
    cuerpo = evento_json("customer.subscription.created", sub_stripe, id: "evt_9")
    evento = @pasarela.verificar_evento(cuerpo, firmar(cuerpo))
    assert_equal [ "evt_9", "customer.subscription.created", INICIO, "sub_1" ],
                 [ evento[:id], evento[:tipo], evento[:creado_en], evento[:objeto]["id"] ]
  end

  test "rechaza firma ausente, de otro secreto, vieja o de otro cuerpo" do
    cuerpo = evento_json("invoice.paid", factura_stripe)
    [ nil, "t=1,v1=abc", firmar(cuerpo, secreto: "whsec_otro"), firmar(cuerpo, en: 1.hour.ago),
      firmar("#{cuerpo} ") ].each do |firma|
      assert_raises(PasarelaPago::FirmaInvalida) { @pasarela.verificar_evento(cuerpo, firma) }
    end
  end

  test "un cuerpo firmado pero inválido es EventoInvalido" do
    [ "no json", "[]", { id: "evt_1" }.to_json ].each do |cuerpo|
      assert_raises(PasarelaPago::EventoInvalido) { @pasarela.verificar_evento(cuerpo, firmar(cuerpo)) }
    end
  end

  test "sin secretos configurados no procesa ni cobra" do
    sin = Pasarelas::Stripe.new(clave: nil, secreto_webhook: nil)
    assert_raises(PasarelaPago::SinConfigurar) { sin.verificar_evento("{}", "t=1") }
    assert_raises(PasarelaPago::SinConfigurar) { sin.crear_portal(cliente_id: "cus_1", retorno_url: "x") }
  end

  test "checkout de suscripción con precio del plan, metadata y cliente existente" do
    recibido = nil
    respuesta = Struct.new(:id, :url).new("cs_1", "https://checkout.stripe.com/c/pay/cs_1")
    reemplazar(Stripe::Checkout::Session, :create, ->(params, opciones) { recibido = [ params, opciones ]; respuesta }) do
      sesion = @pasarela.crear_checkout(usuario_id: USUARIO, plan: Planes.por_id("plan_anual"), cliente_id: "cus_1",
                                        exito_url: "https://a/ok", cancelar_url: "https://a/no")
      assert_equal({ id: "cs_1", url: "https://checkout.stripe.com/c/pay/cs_1" }, sesion)
    end
    params, opciones = recibido
    assert_equal [ "subscription", USUARIO, "cus_1", { api_key: "sk_test_x" } ],
                 [ params[:mode], params[:client_reference_id], params[:customer], opciones ]
    precio = params[:line_items].first[:price_data]
    assert_equal [ "usd", 12_000, { interval: "year" } ], [ precio[:currency], precio[:unit_amount], precio[:recurring] ]
    assert_equal({ usuario_id: USUARIO, plan: "ANUAL" }, params[:subscription_data][:metadata])
  end

  test "cancelar al final y portal" do
    sub = Stripe::Subscription.construct_from(sub_stripe(cancelar: true))
    reemplazar(Stripe::Subscription, :update, ->(id, params, _o) { assert_equal [ "sub_1", { cancel_at_period_end: true } ], [ id, params ]; sub }) do
      assert @pasarela.cancelar_al_final("sub_1")[:cancelar_al_final]
    end
    portal = Struct.new(:url).new("https://billing.stripe.com/p/session/1")
    reemplazar(Stripe::BillingPortal::Session, :create, portal) do
      assert_equal portal.url, @pasarela.crear_portal(cliente_id: "cus_1", retorno_url: "https://a")
    end
  end

  test "un error de Stripe es NoDisponible" do
    reemplazar(Stripe::BillingPortal::Session, :create, ->(*) { raise Stripe::APIConnectionError, "sin red" }) do
      assert_raises(PasarelaPago::NoDisponible) { @pasarela.crear_portal(cliente_id: "cus_1", retorno_url: "https://a") }
    end
  end

  test "normaliza también los campos de las API anteriores" do
    viejo = { "id" => "sub_1", "customer" => { "id" => "cus_2" }, "status" => "active", "current_period_end" => INICIO.to_i,
              "metadata" => {} }
    ext = Pasarelas::Normalizar.suscripcion(viejo)
    assert_equal [ "cus_2", INICIO, nil, false ], ext.values_at(:cliente_id, :periodo_fin, :plan, :cancelar_al_final)
    fac = Pasarelas::Normalizar.factura({ "id" => "in_1", "subscription" => "sub_1", "status" => "open",
                                          "amount_due" => 999, "currency" => "usd", "attempt_count" => 0 })
    assert_equal [ "sub_1", BigDecimal("9.99"), 1 ], fac.values_at(:suscripcion_externa_id, :monto, :intento)
  end
  test "estado: la gema mantiene la firma retrieve(params, opts) que imita el reemplazo" do
    assert_equal [ [ :opt, :params ], [ :opt, :opts ] ], Stripe::Balance.method(:retrieve).parameters
  end

  test "estado: operativo con latencia, sin llave o con la llave rechazada" do
    saldo = Struct.new(:livemode).new(false)
    # El reemplazo imita la firma real, retrieve(params = {}, opts = {}): la llave debe ir en opts.
    retrieve = lambda do |params = {}, opts = {}|
      assert_equal [ {}, { api_key: "sk_test_x" } ], [ params, opts ]
      saldo
    end
    reemplazar(Stripe::Balance, :retrieve, retrieve) do
      e = @pasarela.estado
      assert_equal [ "Stripe", "test", "OPERATIVO", true ], [ e[:proveedor], e[:modo], e[:estado], e[:webhook_configurado] ]
      assert_kind_of Integer, e[:latencia_ms]
      refute_includes e.to_s, "sk_test_x"
    end
    assert_equal "NO_CONFIGURADO", Pasarelas::Stripe.new(clave: nil, secreto_webhook: nil).estado[:estado]
    reemplazar(Stripe::Balance, :retrieve, ->(*) { raise Stripe::AuthenticationError, "mala" }) do
      assert_equal [ "CAIDO", "Stripe rechazó la llave" ], @pasarela.estado.values_at(:estado, :detalle)
    end
    reemplazar(Stripe::Balance, :retrieve, ->(*) { raise Stripe::APIConnectionError, "sin red" }) do
      assert_equal "CAIDO", @pasarela.estado[:estado]
    end
    assert_equal "live", Pasarelas::Stripe.new(clave: "rk_live_y", secreto_webhook: nil).then { |p|
      reemplazar(Stripe::Balance, :retrieve, saldo) { p.estado[:modo] }
    }
  end

  test "checkout de depósito: pago único con metadata, vence en 30 minutos" do
    recibido = nil
    respuesta = Struct.new(:id, :url).new("cs_p", "https://checkout.stripe.com/c/pay/cs_p")
    reemplazar(Stripe::Checkout::Session, :create, ->(params, opciones) { recibido = [ params, opciones ]; respuesta }) do
      sesion = @pasarela.crear_checkout_pago(deposito_id: "dep-1", usuario_id: USUARIO, monto: BigDecimal("150.25"),
                                             moneda: "USD", exito_url: "https://a/ok", cancelar_url: "https://a/no")
      assert_equal({ id: "cs_p", url: "https://checkout.stripe.com/c/pay/cs_p" }, sesion)
    end
    params, = recibido
    assert_equal [ "payment", USUARIO, "https://a/ok", "https://a/no" ],
                 [ params[:mode], params[:client_reference_id], params[:success_url], params[:cancel_url] ]
    assert_equal [ "usd", 15_025 ], params[:line_items].first[:price_data].values_at(:currency, :unit_amount)
    assert_equal({ tipo: "deposito", deposito_id: "dep-1", usuario_id: USUARIO }, params[:payment_intent_data][:metadata])
    assert_in_delta 30.minutes.from_now.to_i, params[:expires_at], 5
  end

  test "reembolso con monto en centavos y clave de idempotencia" do
    recibido = nil
    refund = Stripe::Refund.construct_from({ "id" => "re_1", "status" => "succeeded" })
    reemplazar(Stripe::Refund, :create, ->(params, opciones) { recibido = [ params, opciones ]; refund }) do
      assert_equal({ id: "re_1", estado: "exitoso" },
                   @pasarela.reembolsar(payment_intent_id: "pi_1", monto: BigDecimal("40.5"), clave: "retiro:m:d"))
    end
    assert_equal [ { payment_intent: "pi_1", amount: 4050, metadata: {} }, { api_key: "sk_test_x", idempotency_key: "retiro:m:d" } ],
                 recibido
    reemplazar(Stripe::Refund, :create, ->(*) { raise Stripe::InvalidRequestError.new("ya reembolsado", nil) }) do
      assert_raises(PasarelaPago::NoDisponible) do
        @pasarela.reembolsar(payment_intent_id: "pi_1", monto: BigDecimal("1"), clave: "c")
      end
    end
  end

  test "normaliza los estados de reembolso, cargos y fallos de pago" do
    normalizar = Pasarelas::Normalizar
    assert_equal %w[exitoso fallido fallido pendiente],
                 %w[succeeded failed canceled pending].map { |e| normalizar.reembolso({ "id" => "re", "status" => e })[:estado] }
    assert_equal({ payment_intent_id: "pi_1", reembolsado: BigDecimal("12.5") },
                 normalizar.cargo({ "payment_intent" => { "id" => "pi_1" }, "amount_refunded" => 1250 }))
    assert_equal "pago_fallido", normalizar.intento_pago({ "id" => "pi" })[:motivo]
    assert normalizar.deposito?({ "metadata" => { "tipo" => "deposito" } })
    assert_not normalizar.deposito?({ "mode" => "subscription" })
  end
end
