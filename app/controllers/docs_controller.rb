# Documentación de la API (repositorios/CLAUDE.md §10): /docs/openapi.json y Swagger UI
# en /docs/, sin JWT. inf01 la publica como /ms11/docs/; la UI pide "openapi.json" con
# ruta relativa, así funciona con y sin el prefijo.
class DocsController < ApplicationController
  ESPECIFICACION = Rails.root.join("docs/endpoints/openapi.yaml")

  def self.especificacion_json
    @especificacion_json ||= YAML.safe_load_file(ESPECIFICACION, permitted_classes: [ Date, Time ]).to_json
  end

  def especificacion
    render json: self.class.especificacion_json
  end

  def ui
    render html: <<~HTML.html_safe
      <!doctype html>
      <html lang="es"><head><meta charset="utf-8"><title>ms11 · Suscripciones · API</title>
      <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.17.14/swagger-ui.css"></head>
      <body><div id="swagger-ui"></div>
      <script src="https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.17.14/swagger-ui-bundle.js"></script>
      <script>SwaggerUIBundle({ url: "openapi.json", dom_id: "#swagger-ui" });</script>
      </body></html>
    HTML
  end
end
