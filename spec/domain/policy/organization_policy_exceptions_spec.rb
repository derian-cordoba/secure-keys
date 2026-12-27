require 'date'
require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Domain::Policy::OrganizationPolicy, 'exceptions') do
  let(:today) { Date.new(2027, 1, 10) }

  def exception(rule, **fields)
    { 'rule' => rule, 'reason' => 'Moving it to the backend', 'ticket' => 'SEC-1', 'owner' => 'payments', 'expires' => Date.new(2027, 3, 31) }
      .merge(fields.transform_keys(&:to_s))
  end

  def policy(exceptions, today: self.today, **sections)
    data = { 'version' => 1, 'exceptions' => exceptions }.merge(sections.transform_keys(&:to_s))
    described_class.parse(data:, origin: 'org.yml', today:)
  end

  def facts(**values)
    SecureKeys::Domain::Policy::Facts.new(**values)
  end

  let(:forbidden) { { secrets: { 'forbidden' => %w[legacy* stripe*] } } }

  it('should waive the listed names, and report the rest with a message naming only them') do
    evaluation = policy([exception('secrets.forbidden', names: %w[legacyKey])], **forbidden).evaluate(facts(names: %w[legacyKey stripeKey apiKey]))

    expect(evaluation.violations.map(&:message)).to(eq(['forbidden secret names: stripeKey (stripe*)']))
    expect(evaluation.waivers.map(&:message)).to(eq(['policy exception SEC-1 waives secrets.forbidden (legacyKey) until 2027-03-31: Moving it to the backend']))
  end

  it('should waive a violation whole when every item is covered, and let enforce! return the waivers') do
    policy = policy([exception('secrets.forbidden', names: %w[legacyKey]), exception('secrets.forbidden', names: %w[stripeKey], ticket: 'SEC-2')], **forbidden)

    expect(policy.violations(facts(names: %w[legacyKey stripeKey]))).to(be_empty)
    expect(policy.enforce!(facts(names: %w[legacyKey stripeKey])).map { |waiver| [waiver.exception.ticket, waiver.items] }).to(eq([['SEC-1', %w[legacyKey]], ['SEC-2', %w[stripeKey]]]))
  end

  it('should waive a whole rule with an exception that has no item scope') do
    policy = policy([exception('sources.ci')], sources: { 'ci' => %w[vault] })

    evaluation = policy.evaluate(facts(backend: 'environment', ci: true))
    expect([evaluation.violations, evaluation.waivers.map(&:items)]).to(eq([[], [[]]]))
  end

  it('should waive configurations of the sandbox rule') do
    policy = policy([exception('generation.script_sandboxing', configurations: %w[Debug])], generation: { 'script_sandboxing' => 'required' })

    expect(policy.violations(facts(sandbox_disabled: %w[Debug]))).to(be_empty)
    expect(policy.violations(facts(sandbox_disabled: %w[Debug Release])).map(&:message)).to(eq(['the user script sandbox must stay on (ENABLE_USER_SCRIPT_SANDBOXING is NO in Release)']))
  end

  it('should apply an exception for some targets only where the target is known and listed') do
    policy = policy([exception('generation.redaction', targets: %w[Widget])], generation: { 'redaction' => 'strict' })

    expect(policy.violations(facts(redaction: :none, target: 'Widget'))).to(be_empty)
    expect(policy.violations(facts(redaction: :none, target: 'App')).map(&:id)).to(eq(%w[generation.redaction]))
    expect(policy.violations(facts(redaction: :none)).map(&:id)).to(eq(%w[generation.redaction]))
  end

  it('should waive the names of rotation rules, from the limits and the statuses') do
    policy = policy([exception('rotation.max_age', names: %w[mapsKey])], rotation: { 'max_age' => '90d' })

    expect(policy.violations(facts(rotation_limits: { 'mapsKey' => 365 * 86_400 }))).to(be_empty)
  end

  it('should stop applying after its expiry date, and apply on it') do
    exceptions = [exception('secrets.forbidden', names: %w[legacyKey])]

    expect(policy(exceptions, today: Date.new(2027, 3, 31), **forbidden).violations(facts(names: %w[legacyKey]))).to(be_empty)
    expect(policy(exceptions, today: Date.new(2027, 4, 1), **forbidden).violations(facts(names: %w[legacyKey])).map(&:id)).to(eq(%w[secrets.forbidden]))
  end

  it('should apply no exception without a date to check it against') do
    expect(policy([exception('secrets.forbidden')], today: nil, **forbidden).violations(facts(names: %w[legacyKey])).size).to(eq(1))
  end

  it('should leave a violation alone when the exception covers none of its items') do
    evaluation = policy([exception('secrets.forbidden', names: %w[otherKey])], **forbidden).evaluate(facts(names: %w[legacyKey]))

    expect([evaluation.violations.size, evaluation.waivers]).to(eq([1, []]))
  end

  it('should refuse an incomplete or unknown exception, naming its place') do
    expect { policy([exception('secrets.forbidden').except('ticket', 'owner')]) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'org.yml: exceptions[0]: missing ticket, owner'))
    expect { policy([exception('secrets.forbiden')]) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /org.yml: exceptions\[0\].rule: unknown rule secrets.forbiden \(expected secure_keys.minimum_version, sources.allowed/))
    expect { policy([exception('sources.ci', expires: 'soon')]) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "org.yml: exceptions[0] (SEC-1).expires: must be a date like 2027-03-31, not 'soon'"))
    expect { policy([exception('sources.ci', scope: 'all')]) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /exceptions\[0\]: unknown key scope/))
    expect { policy({}) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'org.yml: exceptions: must be a list'))
  end

  it('should refuse a scope that the rule has nothing to narrow by') do
    expect { policy([exception('secrets.forbidden', targets: %w[App])]) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "org.yml: exceptions[0] (SEC-1).targets: secrets.forbidden can't be scoped by targets (only generation.script_sandboxing, generation.redaction)"))
    expect { policy([exception('sources.ci', names: %w[apiKey])]) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /sources.ci can't be scoped by names/))
    expect { policy([exception('generation.redaction', configurations: %w[Debug])]) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /can't be scoped by configurations/))
  end

  it('should accept a quoted date') do
    expect(policy([exception('sources.ci', expires: '2027-02-01')]).exceptions.first.expires).to(eq(Date.new(2027, 2, 1)))
  end

  it('should refuse an exception the exceptions_policy forbids') do
    rules = { 'max_days' => 30, 'not_waivable' => %w[secure_keys.minimum_version] }

    expect { policy([exception('secure_keys.minimum_version')], exceptions_policy: rules) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "org.yml: exceptions: SEC-1 waives secure_keys.minimum_version, which the policy says can't be waived"))
    expect { policy([exception('sources.ci')], exceptions_policy: rules) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'org.yml: exceptions: SEC-1 expires 2027-03-31, more than 30 days from today (exceptions_policy.max_days)'))
    expect(policy([exception('sources.ci', expires: Date.new(2027, 2, 9))], exceptions_policy: rules).exceptions.size).to(eq(1))
  end

  it('should refuse an invalid exceptions_policy') do
    expect { policy([], exceptions_policy: { 'max_days' => 0 }) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'org.yml: exceptions_policy.max_days: must be a whole number of days, 1 or more'))
    expect { policy([], exceptions_policy: { 'not_waivable' => %w[everything] }) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /exceptions_policy.not_waivable: unknown rule everything/))
    expect { policy([], exceptions_policy: { 'local' => 'maybe' }) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "org.yml: exceptions_policy.local: must be allowed, forbidden, not 'maybe'"))
  end

  describe('in a file that extends a central policy') do
    def base(**sections)
      described_class.parse(data: { 'version' => 1 }.merge(sections.transform_keys(&:to_s)), origin: 'base.yml', today:)
    end

    it("should take the repository's exceptions under the base's exceptions_policy") do
      merged = described_class.merge(base: base(exceptions_policy: { 'max_days' => 90 }, **forbidden), local: policy([exception('secrets.forbidden', names: %w[legacyKey])]))

      expect(merged.violations(facts(names: %w[legacyKey]))).to(be_empty)
      expect(merged.exception_policy.max_days).to(eq(90))
    end

    it('should check the exceptions against the base') do
      expect { described_class.merge(base: base(exceptions_policy: { 'max_days' => 30 }), local: policy([exception('sources.ci')])) }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /\Aorg.yml \(extends base.yml\): exceptions: SEC-1 expires 2027-03-31, more than 30 days/))
      expect { described_class.merge(base: base(exceptions_policy: { 'local' => 'forbidden' }), local: policy([exception('sources.ci')])) }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /doesn't allow exceptions in org.yml \(exceptions_policy.local: forbidden\)/))
    end

    it('should keep exceptions_policy in the base, and exceptions out of it for now') do
      expect { described_class.merge(base: base, local: policy([], exceptions_policy: { 'max_days' => 365 })) }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /exceptions_policy: belongs in the central policy/))
      expect { described_class.merge(base: base(exceptions: [exception('sources.ci')]), local: policy([])) }
        .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /the central policy can't list exceptions yet/))
    end
  end
end
