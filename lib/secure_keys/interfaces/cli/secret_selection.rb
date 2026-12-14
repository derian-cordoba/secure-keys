require_relative 'runtime_configuration'
require_relative '../../application/environment_catalog'
require_relative '../../infrastructure/environments/yaml_repository'
require_relative '../../infrastructure/secrets/environment_secret_source'
require_relative '../../infrastructure/secrets/keychain_secret_source'

module SecureKeys
  module CLI
    # Where `secure-keys source` reads secrets from, shared with `secure-keys doctor` so
    # the two cannot disagree: an environment from .secure-keys.yml when one is selected,
    # else the global --identifier / --delimiter and CI auto-detection.
    class SecretSelection
      # @param environment_name [String, nil] from --env or SECURE_KEYS_ENV
      def initialize(environment_name:)
        @environment_name = environment_name.to_s
      end

      # @return [Environment::EnvironmentConfig, nil]
      # @raise [Environment::Error] when .secure-keys.yml or the environment is missing
      def environment
        return if @environment_name.empty?

        @environment ||= Environment::EnvironmentCatalog.new(repository: Environment::Config.new).fetch(name: @environment_name)
      end

      def environment_name
        environment&.name
      end

      # True when values come from environment variables rather than the Keychain
      def ci?
        environment ? environment.ci_mode? : Globals.ci?
      end

      def source
        if ci?
          Core::Environment::CI.new(delimiter:)
        else
          Core::Environment::Keychain.new(identifier:)
        end
      end

      def identifier
        environment ? environment.identifier : Globals.key_access_identifier
      end

      def delimiter
        environment ? environment.delimiter : Globals.key_delimiter
      end

      # Names fixed by `keys:` in .secure-keys.yml, or nil to read the name list from +identifier+
      def names
        environment&.keys&.then { |keys| keys.empty? ? nil : keys }
      end

      def server_only
        environment ? environment.server_only : []
      end
    end
  end
end
