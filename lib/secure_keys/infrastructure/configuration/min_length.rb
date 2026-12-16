require_relative 'validation_defaults'

module SecureKeys
  module Infrastructure
    module Configuration
      # Minimum length requirements by key type
      MIN_LENGTHS = {
        api_key: ScannerSettings.api_key_length,
        token: ScannerSettings.token_length,
        secret: ScannerSettings.secret_length,
        password: ScannerSettings.password_length,
        key: ScannerSettings.key_length,
      }.freeze
    end
  end
end
