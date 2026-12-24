module SecureKeys
  module Domain
    module Policy
      # One broken rule. +rule+ names it (sources, secrets, generation, analytics, secure_keys);
      # +message+ says what breaks it, never with a secret value; +fix+ is a Diagnostics::Fix kind
      # and its details, for `doctor`.
      Violation = Data.define(:rule, :message, :fix, :details) do
        def initialize(rule:, message:, fix:, details: {})
          super
        end
      end
    end
  end
end
