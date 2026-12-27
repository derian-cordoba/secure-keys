module SecureKeys
  module Domain
    module Policy
      # What the policy says about some facts: the violations that stand, and the Waivers of those
      # exceptions let through
      Evaluation = Data.define(:violations, :waivers) do
        def initialize(violations: [], waivers: [])
          super
        end

        # @param other [Evaluation]
        # @return [Evaluation] both together
        def +(other)
          Evaluation.new(violations: violations + other.violations, waivers: waivers + other.waivers)
        end

        def passed?
          violations.empty?
        end
      end
    end
  end
end
