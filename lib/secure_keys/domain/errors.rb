require_relative '../errors'

module SecureKeys
  module Domain
    # A secret, or the list of secret names, can't be read
    class SecretUnavailable < SecureKeys::Error; end

    # Secret names can't be turned into valid, unique Swift identifiers
    class InvalidSecretName < SecureKeys::Error; end

    # A secret must not be embedded in an app binary
    class SecretRejected < SecureKeys::Error; end

    # A secret already exists and the caller did not ask to replace it
    class SecretConflict < SecureKeys::Error; end
  end
end
