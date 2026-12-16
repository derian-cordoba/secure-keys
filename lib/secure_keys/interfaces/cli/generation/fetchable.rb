module SecureKeys
  module Core
    module Console
      module Argument
        # Shared fetch/set behaviour for option handlers (see CLI::OptionHandler).
        # Included in +class << self+, so the methods are class-level accessors over the
        # handler's +arguments+ hash.
        module Fetchable
          # The only options still read from a bare variable (XCFRAMEWORK_ADD, …); removed in 3.0
          LEGACY_BARE_PREFIX = :xcframework

          # Fetch an argument value, falling back to SECURE_KEYS_<KEY>, then +default+.
          # Empty strings count as unset. There is deliberately no fallback to the bare <KEY>:
          # names like OUTPUT, NAME, STAGED or VERBOSE are set by shells, CI and Xcode for
          # unrelated reasons and would silently change a command. The one exception is the
          # deprecated XCFramework mode, whose README documents XCFRAMEWORK_* without the prefix;
          # it goes away with that mode in 3.0.
          #
          # @param key [Symbol, Array<Symbol>] The argument key (or nested key path)
          # @param default [Object] The value to return when nothing is found
          # @return [Object] The resolved value
          def fetch(key:, default: nil)
            keys = Array(key).map(&:to_sym)
            value = arguments.dig(*keys)
            name = keys.join('_').upcase
            variable = ENV.fetch("SECURE_KEYS_#{name}", nil)
            legacy = keys.first == LEGACY_BARE_PREFIX ? ENV.fetch(name, nil) : nil
            presence(value) || presence(variable) || presence(legacy) || default
          end

          # Update a single argument value
          # @param key [Symbol] The argument key to update
          # @param value [Object] The new value
          # @return [void]
          def set(key:, value:)
            arguments[key.to_sym] = value
          end

          private

          def presence(value)
            value == '' ? nil : value
          end
        end
      end
    end
  end
end
