require_relative '../invocation'
require_relative '../generation/fetchable'

module SecureKeys
  module Source
    module Console
      module Argument
        # Resolved options for `secure-keys source`. Each option falls back to
        # SECURE_KEYS_<NAME> (e.g. SECURE_KEYS_ENV set as an Xcode build setting).
        class Handler
          class << self
            include Core::Console::Argument::Fetchable

            def arguments
              invocation = SecureKeys::CLI::Invocation.current
              invocation ? invocation.options(handler: self, defaults: DEFAULTS) : @arguments
            end
          end

          DEFAULTS = {
            output: nil,
            env: nil,
            access_level: nil,
            type_name: nil,
            allow_production: nil,
            redacted: nil,
            # install
            target: nil,
            xcodeproj: nil,
            command: nil,
            environments: nil,
            disable_script_sandboxing: nil,
            strict: nil,
            # uninstall
            clean: nil,
          }.freeze

          @arguments = DEFAULTS.dup
        end
      end
    end
  end
end
