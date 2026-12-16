require_relative '../../errors'

module SecureKeys
  module Domain
    module Environments
      # .secure-keys.yml is missing, invalid, or doesn't define what was asked for
      class ConfigurationError < SecureKeys::Error; end

      # The requested environment isn't defined
      class UnknownEnvironment < ConfigurationError; end
    end
  end
end
