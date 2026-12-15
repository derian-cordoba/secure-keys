require_relative '../../infrastructure/process/runner'
require_relative '../../domain/secrets/secret_name'
require_relative 'env_file'

module SecureKeys
  module CLI
    # Scope legacy OptionParser callbacks and their option stores to one invocation.
    class Invocation
      attr_reader :argv

      def initialize(argv:)
        @argv = argv.dup
        @stores = {}
      end

      def options(handler:, defaults:)
        @stores[handler] ||= defaults.dup
      end

      def self.current
        Thread.current[:secure_keys_invocation]
      end

      def self.argv
        current ? current.argv : ARGV
      end

      def run
        previous = self.class.current
        Thread.current[:secure_keys_invocation] = self
        yield
        0
      rescue Infrastructure::ProcessFailure, Domain::SecretUnavailable, Domain::SecretRejected, Domain::InvalidSecretName, EnvFile::Error => e
        warn e.message
        1
      rescue SystemExit => e
        e.status
      ensure
        Thread.current[:secure_keys_invocation] = previous
      end
    end
  end
end
