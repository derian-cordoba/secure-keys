require_relative '../option_handler'

module SecureKeys
  module Keys
    module Console
      module Argument
        # Resolved options for `secure-keys keys`.
        class Handler < SecureKeys::CLI::OptionHandler
          DEFAULTS = {
            env: nil,
            update: nil,
          }.freeze
        end
      end
    end
  end
end
