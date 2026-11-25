ENV["RAILS_ENV"] ||= "test"
require "simplecov"
SimpleCov.start "rails" do
  enable_coverage :branch
  minimum_coverage 80
  skip %w[/config/ /db/ /test/]
end

require_relative "../config/environment"
require "rails/test_help"
Dir[File.join(__dir__, "support/**/*.rb")].each { |f| require f }

module ActiveSupport
  class TestCase
    include StripeDatos
    include Reemplazo

    setup do
      PasarelaPago.actual = PasarelaFalsa.new
      Ms06Fondos.actual = Ms06Falso.new
    end
    teardown do
      PasarelaPago.actual = nil
      Ms06Fondos.actual = nil
    end
  end
end
