require "test_helper"

class SincronizadorTest < ActiveSupport::TestCase
  def aplicar(obj, cuando = INICIO)
    Sincronizador.aplicar_suscripcion(Pasarelas::Normalizar.suscripcion(obj), ocurrido_en: cuando)
  end

  test "activarse publica SuscripcionActivada con el sobre común" do
    s = aplicar(sub_stripe)
    assert_equal [ "activa", "MENSUAL", "cus_1" ], [ s.estado, s.plan, s.stripe_cliente_id ]
    evento = eventos_publicados.sole
    assert_equal %w[SuscripcionActivada 1 ms11], [ evento["tipo"], evento["version"].to_s, evento["productor"] ]
    assert_equal [ USUARIO, s.id, "MENSUAL", "2026-12-12T15:00:00Z" ],
                 evento.values_at("usuarioId", "suscripcionId", "plan", "periodoFin")
    assert_equal evento["eventId"], EventoOutbox.sole.id
  end

  test "el mismo estado no repite el evento y la renovación sí lo publica" do
    aplicar(sub_stripe)
    aplicar(sub_stripe, INICIO + 1.minute)
    assert_equal 1, EventoOutbox.count
    aplicar(sub_stripe(fin: INICIO + 60.days), INICIO + 30.days)
    assert_equal %w[2026-12-12T15:00:00Z 2027-01-11T15:00:00Z], eventos_publicados.map { |e| e["periodoFin"] }
  end

  test "cancelar al final avisa que sigue premium hasta periodoFin y reactivar vuelve a activar" do
    aplicar(sub_stripe)
    s = aplicar(sub_stripe(cancelar: true, motivo: "cancellation_requested"), INICIO + 1.day)
    assert s.cancelar_al_final
    assert_equal INICIO + 1.day, s.cancelada_en
    cancelada = eventos_publicados("SuscripcionCancelada").sole
    assert_equal [ true, "2026-12-12T15:00:00Z", "cancellation_requested" ],
                 cancelada.values_at("cancelarAlFinal", "periodoFin", "motivo")
    aplicar(sub_stripe(cancelar: true), INICIO + 2.days)
    assert_equal 1, eventos_publicados("SuscripcionCancelada").size
    s = aplicar(sub_stripe, INICIO + 3.days)
    assert_nil s.cancelada_en
    assert_equal 2, eventos_publicados("SuscripcionActivada").size
  end

  test "terminar publica SuscripcionCancelada sin periodo restante" do
    aplicar(sub_stripe)
    fin = INICIO + 5.days
    s = aplicar(sub_stripe(estado: "canceled", terminada: fin), fin)
    assert_equal [ "cancelada", fin ], [ s.estado, s.periodo_fin ]
    evento = eventos_publicados("SuscripcionCancelada").sole
    assert_equal [ false, fin.iso8601 ], evento.values_at("cancelarAlFinal", "periodoFin")
  end

  test "una suscripción que nunca se pagó termina sin aviso" do
    aplicar(sub_stripe(estado: "incomplete"))
    s = aplicar(sub_stripe(estado: "incomplete_expired"), INICIO + 1.day)
    assert_equal "vencida", s.estado
    assert_equal 0, EventoOutbox.count
  end

  test "un evento más viejo que el último aplicado se descarta" do
    aplicar(sub_stripe(cancelar: true), INICIO + 1.hour)
    s = aplicar(sub_stripe, INICIO)
    assert s.cancelar_al_final
  end

  test "sin usuario o con datos inválidos no crea nada" do
    assert_nil aplicar(sub_stripe(usuario: nil))
    assert_nil aplicar(sub_stripe(usuario: "no-es-uuid"))
    assert_nil Sincronizador.aplicar_suscripcion({ id: nil }, ocurrido_en: INICIO)
    assert_equal 0, Suscripcion.count
  end

  test "el plan sale del intervalo si falta en metadata" do
    obj = sub_stripe(intervalo: "year")
    obj["metadata"].delete("plan")
    assert_equal "ANUAL", aplicar(obj).plan
  end

  test "un pago fallido publica PagoFallido por intento y un pago exitoso actualiza el mismo pago" do
    aplicar(sub_stripe)
    proximo = INICIO + 3.days
    fac = Pasarelas::Normalizar.factura(factura_stripe(estado: "open", intento: 2, proximo: proximo))
    pago = Sincronizador.registrar_factura(fac, fallida: true, ocurrido_en: INICIO + 1.day)
    evento = eventos_publicados("PagoFallido").sole
    assert_equal [ USUARIO, pago.id, "12.00", "USD", 2, proximo.iso8601 ],
                 evento.values_at("usuarioId", "pagoId", "monto", "moneda", "intento", "proximoIntento")
    pagado = Sincronizador.registrar_factura(Pasarelas::Normalizar.factura(factura_stripe), fallida: false,
                                             ocurrido_en: INICIO + 3.days)
    assert_equal [ pago.id, "pagado", 12 ], [ pagado.id, pagado.estado, pagado.monto ]
    assert_nil pagado.proximo_intento
  end

  test "una factura que llega antes que la suscripción la crea pendiente" do
    pago = Sincronizador.registrar_factura(Pasarelas::Normalizar.factura(factura_stripe(sub: "sub_9")), fallida: false,
                                           ocurrido_en: INICIO)
    assert_equal [ "pendiente", USUARIO ], [ pago.suscripcion.estado, pago.suscripcion.usuario_id ]
    assert_nil Sincronizador.registrar_factura(Pasarelas::Normalizar.factura(factura_stripe(sub: nil)), fallida: false,
                                               ocurrido_en: INICIO)
  end
end
