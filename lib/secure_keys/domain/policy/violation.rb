module SecureKeys
  module Domain
    module Policy
      # One broken rule. +id+ names the rule precisely and never changes (sources.allowed,
      # generation.script_sandboxing…): exceptions and reports refer to it. +rule+ is its section
      # (sources, secrets, generation, analytics, rotation, secure_keys), the first part of the id.
      # +message+ says what breaks it, never with a secret value; +fix+ is a Diagnostics::Fix kind
      # and its details, for `doctor`.
      Violation = Data.define(:id, :rule, :message, :fix, :details) do
        def initialize(id:, message:, fix:, details: {}, rule: id.split('.').first)
          super
        end
      end
    end
  end
end
