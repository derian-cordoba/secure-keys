module SecureKeys
  module Domain
    # Where a secret's value is found, without the value.
    # found: whether it is available; where: a description of where it was found;
    # tried: the places looked at when it was not
    SecretLocation = Data.define(:found, :where, :tried)
  end
end
