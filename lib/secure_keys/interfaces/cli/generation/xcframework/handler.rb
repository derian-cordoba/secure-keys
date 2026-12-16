require_relative '../../option_handler'
module SecureKeys
  module Core
    module Console
      module Argument
        module XCFramework
          class Handler < SecureKeys::CLI::OptionHandler
            # Configure the default arguments
            DEFAULTS = {
              add: true,
              configuration: 'Release',
              replace: false,
              target: nil,
              xcodeproj: nil,
            }.freeze
          end
        end
      end
    end
  end
end
