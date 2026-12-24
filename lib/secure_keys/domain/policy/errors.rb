require_relative '../../errors'

module SecureKeys
  module Domain
    module Policy
      # The organization policy file can't be understood. Unknown keys are errors too: a typo must
      # never quietly turn a rule off.
      class InvalidPolicy < SecureKeys::Error; end

      # A command would break the organization policy
      class PolicyViolation < SecureKeys::Error; end
    end
  end
end
