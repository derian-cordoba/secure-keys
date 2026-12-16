require_relative '../option_handler'

module SecureKeys
  module Doctor
    module Console
      module Argument
        # Resolved options for `secure-keys doctor`.
        class Handler < SecureKeys::CLI::OptionHandler
          DEFAULTS = {
            env: nil,
            target: nil,
            xcodeproj: nil,
            allow_production: nil,
          }.freeze
        end
      end
    end
  end
end
