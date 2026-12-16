require_relative 'secure_keys/version'
require_relative 'secure_keys/interfaces/cli/app'
require_relative 'secure_keys/interfaces/ruby_api/scanner'
require_relative 'secure_keys/interfaces/ruby_api/validator'

module SecureKeys
  # Runs the command line and returns its exit status
  def self.run(argv = ARGV)
    CLI::App.new.call(argv)
  end
end
