require_relative 'evaluation'
require_relative 'waiver'

module SecureKeys
  module Domain
    module Policy
      # Applies a policy's active exceptions to one violation. An exception without a scope waives
      # the whole violation. Scoped ones waive their names or configurations: the rule runs again
      # on facts without them, so what remains is reported with a message naming only what remains.
      class ExceptionMatcher
        # @param exceptions [Array<PolicyException>] the exceptions that apply today
        def initialize(exceptions:)
          @exceptions = exceptions
        end

        # @param rule [#violations] the rule that reported +violation+
        # @param violation [Violation]
        # @param facts [Facts] what the rule was checked against
        # @return [Evaluation] what still stands of +violation+, and what was waived
        def apply(rule:, violation:, facts:)
          matching = @exceptions.select { |exception| exception.applies_to?(rule_id: violation.id, target: facts.target) }
          return Evaluation.new(violations: [violation]) if matching.empty?

          whole = matching.find { |exception| !exception.scoped_items? }
          return Evaluation.new(waivers: [Waiver.new(exception: whole, violation:, items: [])]) if whole

          narrow(rule:, violation:, facts:, exceptions: matching)
        end

        private

        def narrow(rule:, violation:, facts:, exceptions:)
          narrowed = facts.without(names: exceptions.flat_map(&:names), configurations: exceptions.flat_map(&:configurations))
          remaining = rule.violations(narrowed).select { |candidate| candidate.id == violation.id }

          waivers = exceptions.filter_map do |exception|
            items = waived_items(exception:, violation:, remaining: remaining.first)
            Waiver.new(exception:, violation:, items:) unless items.empty?
          end
          Evaluation.new(violations: remaining, waivers:)
        end

        # The names or configurations of +violation+ that +exception+ lists and that no longer
        # appear once the exceptions are applied
        def waived_items(exception:, violation:, remaining:)
          %i[names configurations].flat_map do |key|
            before = Array(violation.details[key])
            after = remaining ? Array(remaining.details[key]) : []
            (before - after) & exception.public_send(key)
          end
        end
      end
    end
  end
end
