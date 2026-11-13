namespace :outbox do
  desc "Publica el outbox de ms11 en inf02 (/critico) hasta recibir SIGTERM"
  task publicar: :environment do
    $stdout.sync = true
    publicador = PublicadorOutbox.new
    %w[TERM INT].each { |senal| Signal.trap(senal) { publicador.detener } }
    publicador.ejecutar
  end
end
