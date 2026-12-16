require_relative '../option_handler'

module SecureKeys
  module Core
    module Console
      module Argument
        class Handler < SecureKeys::CLI::OptionHandler
          # Configure the default arguments
          DEFAULTS = {
            ci: false,
            delimiter: nil,
            generate: true,
            identifier: nil,
            verbose: false,
          }.freeze

          # Append a hash value into a nested key, initialising it when absent
          # @param key [Symbol] the argument key
          # @param value [Hash] the hash to merge in
          def self.deep_merge(key:, value:)
            arguments[key.to_sym] ||= {}
            arguments[key.to_sym].merge!(value)
          end
        end
      end
    end
  end
end
