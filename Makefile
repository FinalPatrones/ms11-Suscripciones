# Calidad de ms11 en local; lo mismo corre en GitHub Actions (.github/workflows/ci.yml).
#   make calidad      RuboCop + Brakeman + bundler-audit + pruebas con cobertura >= 80 %
#   make lint         RuboCop (estilo) y Brakeman (seguridad estática): los dos linters
#   make pruebas      pruebas (requiere PostgreSQL en DATABASE_URL)
#   make integracion  colección Postman contra un ms11 levantado (MS11_URL)

MS11_URL ?= http://localhost:8111

.PHONY: calidad lint auditoria pruebas integracion

calidad: lint auditoria pruebas

lint:
	bin/rubocop
	bin/brakeman --no-pager -q

auditoria:
	bin/bundler-audit

pruebas:
	RAILS_ENV=test bin/rails db:test:prepare test

integracion:
	npx --yes newman@6 run postman/ms11-suscripciones.postman_collection.json --env-var base_url=$(MS11_URL)
