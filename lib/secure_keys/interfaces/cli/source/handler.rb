require_relative '../option_handler'

module SecureKeys
  module Source
    module Console
      module Argument
        # Resolved options for `secure-keys source`. Each option falls back to
        # SECURE_KEYS_<NAME> (e.g. SECURE_KEYS_ENV set as an Xcode build setting).
        class Handler < SecureKeys::CLI::OptionHandler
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
        end
      end
    end
  end
end
