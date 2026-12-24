require_relative 'duration'
require_relative '../environments/errors'

module SecureKeys
  module Domain
    module Rotation
      # An environment's `rotation:` in .secure-keys.yml:
      #
      #   rotation:
      #     max_age: 90d        # every secret of the environment
      #     keys:
      #       mapsKey: 365d     # one secret's own limit
      Settings = Data.define(:max_age, :keys)

      # In a class body rather than Data.define's block, so the constants belong to the class
      class Settings
        KEYS = %w[max_age keys].freeze

        def initialize(max_age: nil, keys: {})
          super
        end

        # @param environment [String] for messages
        # @param data [Hash, nil] the `rotation:` mapping
        # @param names [Array<String>] the environment's keys:, empty when the names come from elsewhere
        # @return [Settings, nil] nil without rotation:
        # @raise [Environments::ConfigurationError]
        def self.from_hash(environment:, data:, names: [])
          return if data.nil?

          prefix = "Environment '#{environment}': rotation:"
          raise Environments::ConfigurationError, "#{prefix} must be a mapping with max_age: or keys:" unless data.is_a?(Hash)

          unknown = data.keys.map(&:to_s) - KEYS
          raise Environments::ConfigurationError, "#{prefix} unknown key #{unknown.join(', ')} (expected #{KEYS.join(', ')})" unless unknown.empty?

          data = data.transform_keys(&:to_s)
          keys = data['keys'] || {}
          raise Environments::ConfigurationError, "#{prefix} keys: must map secret names to a max age" unless keys.is_a?(Hash)

          unlisted = keys.keys.map(&:to_s) - names
          raise Environments::ConfigurationError, "#{prefix} keys: names #{unlisted.join(', ')}, which #{unlisted.length > 1 ? "aren't" : "isn't"} in keys:" if !names.empty? && !unlisted.empty?

          new(
            max_age: data['max_age'].nil? ? nil : duration(data['max_age'], "#{prefix} max_age"),
            keys: keys.to_h { |name, value| [name.to_s, duration(value, "#{prefix} keys: #{name}")] }
          )
        end

        def self.duration(value, key)
          Duration.seconds(value) || raise(Environments::ConfigurationError, "#{key} must be a duration like 90d, 12w, 1y, 12h or 30min, not '#{value}'")
        end
        private_class_method :duration
      end
    end
  end
end
