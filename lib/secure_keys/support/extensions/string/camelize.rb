require_relative '../../../domain/secrets/secret_name'

module Camelize
  def camelize
    SecureKeys::Domain::SecretName.new(value: self).swift_name
  end
end
