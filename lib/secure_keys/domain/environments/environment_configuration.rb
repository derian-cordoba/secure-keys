require_relative 'errors'
require_relative 'one_password_settings'

module SecureKeys
  module Domain
    module Environments
      # Represents the configuration for a single named environment
      class EnvironmentConfig
        # Where secret values can come from
        SOURCES = %w[keychain environment command 1password].freeze

        # Sources that read from a secret manager, and so need an explicit keys: list
        EXTERNAL_SOURCES = %w[command 1password].freeze

        # Replaced by each secret's name in a `command` source
        NAME_PLACEHOLDER = '{name}'.freeze

        # @return [String] The environment name (e.g. "development", "production")
        attr_reader :name

        # @return [String] The Keychain service / ENV identifier used to fetch the key list
        attr_reader :identifier

        # @return [String] The delimiter used to split the key list (default: ",")
        attr_reader :delimiter

        # @return [String] Where secrets are read from: "keychain", "environment", "command" or "1password"
        attr_reader :source

        # @return [String, nil] For a `command` source, the command that prints one secret's value,
        #   with {name} where the secret's name goes
        attr_reader :command

        # @return [OnePasswordSettings, nil] For a `1password` source, the vault and item to read
        attr_reader :onepassword

        # @return [Array<String>] The list of secret key names for this environment
        attr_reader :keys

        # @return [Array<String>] Keys that must never be embedded in an app (kept on a server)
        attr_reader :server_only

        # Build an EnvironmentConfig from a raw YAML hash entry
        # @param name [String] The environment name
        # @param data [Hash] The raw YAML hash for this environment
        # @return [EnvironmentConfig]
        # @raise [ConfigurationError] for an unknown source, or a secret manager source without its settings or keys
        def self.from_hash(name:, data:)
          delimiter = data['delimiter'].to_s.empty? ? ',' : data['delimiter'].to_s
          # Accept `keys: "a,b"` as well as a YAML list
          keys = data['keys'] || []
          keys = keys.split(delimiter).map(&:strip).reject(&:empty?) if keys.is_a?(String)

          new(
            name:,
            identifier: data['identifier'] || "secure-keys-#{name}",
            delimiter:,
            source: data['source'] || 'keychain',
            keys:,
            server_only: data['server_only'] || [],
            command: data['command'],
            onepassword: onepassword_settings(name:, data:)
          )
        end

        # @param name [String] The environment name
        # @param identifier [String] The Keychain / ENV identifier for the key list
        # @param delimiter [String] The key-list delimiter
        # Only parsed for a `1password` source, so other environments may keep the block around
        def self.onepassword_settings(name:, data:)
          return unless data['source'].to_s.strip.casecmp?('1password')

          OnePasswordSettings.from_hash(environment: name, data: data['1password'])
        end
        private_class_method :onepassword_settings

        # @param source [String] "keychain", "environment", "command" or "1password" (case-insensitive)
        # @param keys [Array<String>] The secret key names
        # @param command [String, nil] The command of a `command` source
        # @param onepassword [OnePasswordSettings, nil] The vault and item of a `1password` source
        # @raise [ConfigurationError] for an unknown source, or a secret manager source without its settings or keys
        def initialize(
          name:,
          identifier:,
          delimiter: ',',
          source: 'keychain',
          keys: [],
          server_only: [],
          command: nil,
          onepassword: nil
        )
          @name = name.to_s.freeze
          @identifier = identifier.to_s.freeze
          @delimiter = delimiter.to_s.freeze
          @source = source.to_s.strip.downcase.freeze
          @keys = Array(keys).map { |key| key.to_s.freeze }.freeze
          @server_only = Array(server_only).map { |key| key.to_s.freeze }.freeze
          @command = command.nil? ? nil : command.to_s.strip.freeze
          @onepassword = onepassword
          validate!
          freeze
        end

        # Returns true when secrets should be read from environment variables (CI mode)
        # @return [Boolean]
        def ci_mode?
          @source == 'environment'
        end

        # Returns true when secrets are printed by a command (an external secret manager's CLI)
        # @return [Boolean]
        def command_mode?
          @source == 'command'
        end

        # Returns true when secrets are read from a 1Password item
        # @return [Boolean]
        def onepassword_mode?
          @source == '1password'
        end

        # Returns a hash representation of the configuration
        # @return [Hash]
        def to_h
          {
            name:,
            identifier:,
            delimiter:,
            source:,
            keys:,
            server_only:,
            command:,
            onepassword: onepassword&.to_h&.compact,
          }.compact
        end

        private

        # A typo in `source:` used to fall back to the Keychain without a word
        def validate!
          unless SOURCES.include?(@source)
            raise ConfigurationError,
                  "Environment '#{@name}' has an unknown source '#{@source}' (expected #{SOURCES.join(', ')})"
          end

          validate_command! if command_mode?
          raise ConfigurationError, "Environment '#{@name}' reads secrets from 1Password, so it needs 1password: with vault: and item:" if onepassword_mode? && @onepassword.nil?

          # The name list can't come from a secret manager: listing every secret it holds would
          # embed whatever happens to be there
          return unless EXTERNAL_SOURCES.include?(@source) && @keys.empty?

          raise ConfigurationError, "Environment '#{@name}' reads secrets #{origin}, so it needs keys: listing the secrets to embed"
        end

        def validate_command!
          return if !@command.to_s.empty? && @command.include?(NAME_PLACEHOLDER)

          raise ConfigurationError,
                "Environment '#{@name}' reads secrets with a command, so it needs command: with #{NAME_PLACEHOLDER} " \
                "where the secret's name goes (e.g. op read \"op://Vault/Item/#{NAME_PLACEHOLDER}\")"
        end

        def origin
          onepassword_mode? ? 'from 1Password' : 'with a command'
        end
      end
    end
  end
end
