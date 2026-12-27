require_relative 'errors'

module SecureKeys
  module Domain
    module Policy
      # The policy a repository follows when its file extends a central one: every rule at its
      # strictest, so the repository can tighten the base but never loosen it. Exceptions come from
      # the repository's file, under the base's exceptions_policy.
      module PolicyMerge
        module_function

        # @param base [OrganizationPolicy] the central policy
        # @param local [OrganizationPolicy] the repository's own
        # @return [OrganizationPolicy]
        # @raise [InvalidPolicy] when the two contradict each other (no source in common, analytics
        #   both forbidden and required), or the repository's file breaks the base's exceptions_policy
        def call(base:, local:)
          origin = "#{local.origin} (extends #{base.origin})"
          check_compatible!(base:, local:)

          OrganizationPolicy.new(
            origin:,
            rules: tightened_rules(base:, local:),
            exceptions: local.exceptions,
            exception_policy: base.exception_policy,
            base: local.base,
            today: local.today
          )
        rescue InvalidPolicy => e
          raise InvalidPolicy, "#{origin}: #{e.message}"
        end

        # Each of the base's rules, tightened by the repository's rule of the same kind
        def tightened_rules(base:, local:)
          base.rules.map do |rule|
            other = local.rules.find { |candidate| candidate.instance_of?(rule.class) }
            other ? rule.tighten(other) : rule
          end
        end

        def check_compatible!(base:, local:)
          raise InvalidPolicy, "extends: #{base.origin} extends another policy; a central policy can't extend one itself" if base.base
          raise InvalidPolicy, 'exceptions_policy: belongs in the central policy, not in the file that extends it' if local.declared_exception_policy
          raise InvalidPolicy, "exceptions: the central policy can't list exceptions yet; list them in #{local.origin}" unless base.exceptions.empty?
          return if local.exceptions.empty? || base.exception_policy.local_allowed?

          raise InvalidPolicy, "exceptions: the central policy doesn't allow exceptions in #{local.origin} (exceptions_policy.local: forbidden)"
        end
        private_class_method :tightened_rules, :check_compatible!
      end
    end
  end
end
