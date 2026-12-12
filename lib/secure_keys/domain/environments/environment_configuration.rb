module SecureKeys
  module Environment
    # Represents the configuration for a single named environment
    class EnvironmentConfig
      # @return [String] The environment name (e.g. "development", "production")
      attr_reader :name

      # @return [String] The Keychain service / ENV identifier used to fetch the key list
      attr_reader :identifier

      # @return [String] The delimiter used to split the key list (default: ",")
      attr_reader :delimiter

      # @return [String] Where secrets are read from: "keychain" or "environment"
      attr_reader :source

      # @return [Array<String>] The list of secret key names for this environment
      attr_reader :keys

      # @return [String] The output directory for the generated xcframework
      attr_reader :output

      # @return [Array<String>] Keys that must never be embedded in an app (kept on a server)
      attr_reader :server_only

      # Build an EnvironmentConfig from a raw YAML hash entry
      # @param name [String] The environment name
      # @param data [Hash] The raw YAML hash for this environment
      # @return [EnvironmentConfig]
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
          output: data['output'] || ".secure-keys/#{name}",
          server_only: data['server_only'] || []
        )
      end

      # @param name [String] The environment name
      # @param identifier [String] The Keychain / ENV identifier for the key list
      # @param delimiter [String] The key-list delimiter
      # @param source [String] "keychain" or "environment"
      # @param keys [Array<String>] The secret key names
      # @param output [String] The xcframework output directory
      def initialize(
        name:,
        identifier:,
        delimiter: ',',
        source: 'keychain',
        keys: [],
        output: nil,
        server_only: []
      )
        @name = name.to_s.freeze
        @identifier = identifier.to_s.freeze
        @delimiter = delimiter.to_s.freeze
        @source = source.to_s.freeze
        @keys = Array(keys).map { |key| key.to_s.freeze }.freeze
        @output = (output || ".secure-keys/#{name}").to_s.freeze
        @server_only = Array(server_only).map { |key| key.to_s.freeze }.freeze
        freeze
      end

      # Returns true when secrets should be read from environment variables (CI mode)
      # @return [Boolean]
      def ci_mode?
        @source == 'environment'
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
          output:,
          server_only:,
        }
      end
    end
  end
end
