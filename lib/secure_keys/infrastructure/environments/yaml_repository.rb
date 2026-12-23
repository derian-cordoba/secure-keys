require 'yaml'
require_relative '../../domain/environments/errors'
require_relative '../../domain/environments/environment_configuration'
require_relative '../../domain/analytics/settings'

module SecureKeys
  module Infrastructure
    module Environments
      # Loads and exposes environment configurations from a YAML file.
      # The default configuration file is +.secure-keys.yml+ in the current directory.
      class YamlRepository
        # The default configuration file path
        CONFIG_FILE = '.secure-keys.yml'.freeze

        # Default YAML template written by +Config.create_default+
        DEFAULT_YAML = <<~YAML.freeze
            environments:
              development:
                identifier: secure-keys-dev
                delimiter: ","
                source: keychain
                keys:
                  - apiKey
                  - debugToken

              staging:
                identifier: secure-keys-staging
                delimiter: ","
                source: environment
                keys:
                  - apiKey
                  - analyticsKey

              production:
                identifier: secure-keys-prod
                delimiter: ","
                source: environment
                keys:
                  - apiKey
                  - analyticsKey

              # Or read every value from a 1Password item, one field per key, in one call:
              # release:
              #   source: 1password
              #   1password:
              #     vault: Mobile
              #     item: iOS Production
              #   keys:
              #     - apiKey
              #
              # Or from one AWS Secrets Manager secret holding a JSON object of names and values. CI
              # assumes role: with its OIDC token (no stored keys); a Mac uses the AWS CLI's profile:
              # store:
              #   source: aws
              #   aws:
              #     secret: mobile/ios/production
              #     region: us-east-1
              #     role: arn:aws:iam::123456789012:role/secure-keys-ci
              #   keys:
              #     - apiKey
              #
              # Or from one HashiCorp Vault KV secret, one key per name. CI logs in to the JWT role:
              # with its OIDC token (no stored token); a Mac uses vault login's token:
              # vault:
              #   source: vault
              #   vault:
              #     address: https://vault.example.com:8200
              #     path: mobile/ios/production
              #     role: secure-keys-ci
              #   keys:
              #     - apiKey
              #
              # Or with any secret manager's CLI ({name} is replaced by each key). Use an absolute
              # path: Xcode build phases run with a minimal PATH.
              # aws:
              #   source: command
              #   command: /opt/homebrew/bin/aws secretsmanager get-secret-value --secret-id mobile/ios/{name} --query SecretString --output text
              #   keys:
              #     - apiKey

          # Report secret reads from the app (secure-keys analytics init, then pick a reporter in code).
          # Events carry an opaque ID per secret, never its name or value.
          # analytics:
          #   enabled: true
          #   configurations: [Debug]
          #   report: first_per_launch   # or every_read
          #   sample_rate: 1.0           # with every_read
          #   event_name: secure_keys_access
        YAML

        # Write the default configuration file to disk
        # @param path [String] The path to write the file to (default: CONFIG_FILE)
        # @return [String] The path of the written file
        def self.create_default(path: CONFIG_FILE)
          File.write(path, DEFAULT_YAML)
          path
        end

        # Load a configuration file
        # @param path [String] The YAML file path (default: CONFIG_FILE)
        def initialize(path: CONFIG_FILE)
          @path = path
          @environments = {}
          @analytics = Domain::Analytics::Settings.new
          load!
        end

        # Returns all loaded environment configurations keyed by name
        # @return [Hash{String => EnvironmentConfig}]
        attr_reader :environments

        # The path of the loaded configuration file
        # @return [String]
        attr_reader :path

        # The `analytics:` block (disabled when absent)
        # @return [Domain::Analytics::Settings]
        attr_reader :analytics

        # Returns the names of all configured environments
        # @return [Array<String>]
        def environment_names
          @environments.keys
        end

        # Fetches an environment configuration by name
        # @param name [String] The environment name
        # @return [EnvironmentConfig]
        # @raise [Error] when the environment is not found
        def get(name:)
          config = @environments[name.to_s]
          raise(Domain::Environments::UnknownEnvironment, "Environment '#{name}' not found in #{@path}") unless config

          config
        end

        # Returns true when the configuration file exists on disk
        # @return [Boolean]
        def exists?
          File.exist?(@path)
        end

        private

        # Parse the YAML file and populate @environments
        # @return [void]
        def load!
          return unless File.exist?(@path)

          raw  = File.read(@path)
          data = YAML.safe_load(
            raw,
            permitted_classes: [],
            permitted_symbols: [],
            aliases: false
          ) || {}
          return unless data.is_a?(Hash)

          @analytics = Domain::Analytics::Settings.from_hash(data['analytics'], source: @path)
          return unless data['environments'].is_a?(Hash)

          data['environments'].each do |name, env_data|
            raise Domain::Environments::ConfigurationError, "Environment '#{name}' in #{@path} must be a mapping of settings" unless env_data.nil? || env_data.is_a?(Hash)

            @environments[name.to_s] = Domain::Environments::EnvironmentConfig.from_hash(name:, data: env_data || {})
          end
        rescue Psych::Exception => e
          raise Domain::Environments::ConfigurationError, "Invalid YAML in #{@path}: #{e.message}"
        end
      end
    end
  end
end
