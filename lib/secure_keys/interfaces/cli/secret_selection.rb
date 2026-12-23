require_relative 'settings'
require_relative '../../application/environment_catalog'
require_relative '../../infrastructure/environments/yaml_repository'
require_relative '../../infrastructure/secrets/aws_secrets_manager_source'
require_relative '../../infrastructure/secrets/command_secret_source'
require_relative '../../infrastructure/secrets/environment_secret_source'
require_relative '../../infrastructure/secrets/keychain_secret_source'
require_relative '../../infrastructure/secrets/one_password_source'
require_relative '../../infrastructure/secrets/vault_source'

module SecureKeys
  module CLI
    # Where secrets are read from, shared by `source`, `doctor` and `keys` so they cannot
    # disagree: an environment from .secure-keys.yml when one is selected, else the
    # --identifier / --delimiter settings and CI auto-detection.
    class SecretSelection
      # @param environment_name [String, nil] from --env or SECURE_KEYS_ENV
      # @param settings [Settings]
      # @param catalog [Application::EnvironmentCatalog]
      def initialize(environment_name:, settings:, catalog:)
        @environment_name = environment_name.to_s
        @settings = settings
        @catalog = catalog
      end

      # @return [Domain::Environments::EnvironmentConfig, nil]
      # @raise [Domain::Environments::ConfigurationError] when .secure-keys.yml or the environment is missing
      def environment
        return if @environment_name.empty?

        @environment ||= @catalog.fetch(name: @environment_name)
      end

      def environment_name
        environment&.name
      end

      # True when values come from environment variables rather than the Keychain
      def ci?
        environment ? environment.ci_mode? : @settings.ci?
      end

      # Where values come from: "keychain", "environment", "command", "1password", "aws" or "vault"
      def backend
        return environment.source if environment

        ci? ? 'environment' : 'keychain'
      end

      # The one store for the selected backend: #fetch reads a value, #locate finds it
      # (without reading it, except for a secret manager, which can only tell by reading)
      def source
        @source ||= case backend
                    when 'command' then Infrastructure::Secrets::CommandSource.new(command: environment.command)
                    when '1password' then Infrastructure::Secrets::OnePasswordSource.new(settings: environment.onepassword)
                    when 'aws' then Infrastructure::Secrets::AwsSecretsManagerSource.new(settings: environment.aws)
                    when 'vault' then Infrastructure::Secrets::VaultSource.new(settings: environment.vault)
                    when 'environment' then Infrastructure::Secrets::EnvironmentSource.new(delimiter:)
                    else Infrastructure::Secrets::KeychainSource.new(identifier:)
                    end
      end

      def identifier
        environment ? environment.identifier : @settings.identifier
      end

      def delimiter
        environment ? environment.delimiter : @settings.delimiter
      end

      # Names fixed by `keys:` in .secure-keys.yml, or nil to read the name list from +identifier+
      def names
        environment&.keys&.then { |keys| keys.empty? ? nil : keys }
      end

      # True when values come from a secret manager (a command, 1Password, AWS or Vault)
      def external?
        Domain::Environments::EnvironmentConfig::EXTERNAL_SOURCES.include?(backend)
      end

      def server_only
        environment ? environment.server_only : []
      end
    end
  end
end
