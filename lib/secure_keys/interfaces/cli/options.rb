require_relative '../../support/extensions/kernel'

module SecureKeys
  module CLI
    # Values a command's parser collected. A missing value falls back to the SECURE_KEYS_<NAME>
    # variable, then to the caller's default. Empty strings count as unset. There is deliberately
    # no fallback to the bare <NAME>: names like OUTPUT, NAME, STAGED or VERBOSE are set by
    # shells, CI and Xcode for unrelated reasons and would silently change a command.
    class Options
      def initialize(values = {}, env: ENV)
        @values = values
        @env = env
      end

      def [](key)
        presence(@values[key.to_sym]) || presence(@env.fetch("SECURE_KEYS_#{key.to_s.upcase}", nil))
      end

      def fetch(key, default = nil)
        value = self[key]
        value.nil? ? default : value
      end

      def flag?(key)
        self[key].to_s.to_bool
      end

      # Set on the command line itself (no environment fallback), e.g. --help
      def given?(key)
        !@values[key.to_sym].nil?
      end

      def []=(key, value)
        @values[key.to_sym] = value
      end

      private

      def presence(value)
        value == '' ? nil : value
      end
    end
  end
end
