module SecureKeys
  module Domain
    module Policy
      # One exception applied to one violation: +violation+ is what the rule reported before the
      # exception, +items+ the names or configurations it waived (empty when it waived the whole rule)
      Waiver = Data.define(:exception, :violation, :items) do
        # "policy exception SEC-1234 waives secrets.forbidden (legacyKey) until 2027-03-31: <reason>"
        def message
          scope = items.empty? ? '' : " (#{items.join(', ')})"
          "policy exception #{exception.ticket} waives #{violation.id}#{scope} until #{exception.expires.iso8601}: #{exception.reason}"
        end
      end
    end
  end
end
