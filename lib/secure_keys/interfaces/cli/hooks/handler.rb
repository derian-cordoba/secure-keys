require_relative '../option_handler'

module SecureKeys
  module Hooks
    module Console
      module Argument
        # Resolved options for `secure-keys hooks`.
        class Handler < SecureKeys::CLI::OptionHandler
          DEFAULTS = {
            command: nil,
            force: nil,
          }.freeze
        end
      end
    end
  end
end
