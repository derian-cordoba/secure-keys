require 'yaml'
require_relative '../../application/environment_catalog'
require_relative '../../domain/environments/environment_configuration'

module SecureKeys
  module Environment
    # Loads and exposes environment configurations from a YAML file.
    # The default configuration file is +.secure-keys.yml+ in the current directory.
    class Config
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
            output: .secure-keys/development

          staging:
            identifier: secure-keys-staging
            delimiter: ","
            source: environment
            keys:
              - apiKey
              - analyticsKey
            output: .secure-keys/staging

          production:
            identifier: secure-keys-prod
            delimiter: ","
            source: environment
            keys:
              - apiKey
              - analyticsKey
            output: .secure-keys/production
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
        load!
      end

      # Returns all loaded environment configurations keyed by name
      # @return [Hash{String => EnvironmentConfig}]
      attr_reader :environments

      # The path of the loaded configuration file
      # @return [String]
      attr_reader :path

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
        raise(UnknownEnvironment, "Environment '#{name}' not found in #{@path}") unless config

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
        return unless data.is_a?(Hash) && data['environments'].is_a?(Hash)

        data['environments'].each do |name, env_data|
          raise Error, "Environment '#{name}' in #{@path} must be a mapping of settings" unless env_data.nil? || env_data.is_a?(Hash)

          @environments[name.to_s] = EnvironmentConfig.from_hash(name:, data: env_data || {})
        end
      rescue Psych::Exception => e
        raise Error, "Invalid YAML in #{@path}: #{e.message}"
      end
    end
  end
end
