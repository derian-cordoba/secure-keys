require 'date'
require 'secure_keys/application/diagnostics/policy_checks'
require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Application::Diagnostics::PolicyChecks) do
  let(:policy) do
    SecureKeys::Domain::Policy::OrganizationPolicy.parse(
      data: { 'version' => 1, 'sources' => { 'ci' => %w[aws] }, 'generation' => { 'redaction' => 'strict' } },
      origin: '.secure-keys-policy.yml'
    )
  end

  def facts(**values)
    SecureKeys::Domain::Policy::Facts.new(**values)
  end

  it('should pass once when every rule holds') do
    checks = described_class.new.call(policy:, facts: { nil => facts(backend: 'aws', ci: true), 'App' => facts(redaction: :strict) })

    expect(checks.map { |check| [check.group, check.status, check.label, check.detail] }).to(eq([['Organization policy', :pass, 'Every rule passes', '.secure-keys-policy.yml']]))
  end

  it('should fail each broken rule, per target, with its fix') do
    checks = described_class.new.call(policy:, facts: { nil => facts(backend: 'environment', ci: true), 'App' => facts(redaction: :redacted) })

    expect(checks.map { |check| [check.status, check.label] }).to(eq([[:fail, 'sources'], [:fail, 'generation (App)']]))
    expect(checks.last.fix).to(have_attributes(kind: :policy_redaction, details: { level: 'strict', target: 'App' }))
  end

  it('should give each broken rule its rule id, and the target as the subject') do
    checks = described_class.new.call(policy:, facts: { nil => facts(backend: 'environment', ci: true), 'App' => facts(redaction: :redacted) })

    expect(checks.map { |check| [check.id, check.subject] }).to(eq([['policy.sources.ci', nil], ['policy.generation.redaction', 'App']]))
  end

  describe('with exceptions') do
    def exception(ticket, expires, **fields)
      { 'rule' => 'secrets.forbidden', 'reason' => 'Moving it to the backend', 'ticket' => ticket, 'owner' => 'payments', 'expires' => expires }.merge(fields)
    end

    def policy_with(exceptions, today: Date.new(2027, 1, 10))
      SecureKeys::Domain::Policy::OrganizationPolicy.parse(
        data: { 'version' => 1, 'secrets' => { 'forbidden' => %w[legacy*] }, 'exceptions' => exceptions },
        origin: '.secure-keys-policy.yml',
        today:
      )
    end

    it('should show a waived violation as a warning naming the exception, never hide it') do
      checks = described_class.new.call(policy: policy_with([exception('SEC-1', Date.new(2027, 3, 31), 'names' => %w[legacyKey])]), facts: { nil => facts(names: %w[legacyKey]) })

      expect(checks.map { |check| [check.status, check.label, check.detail] }).to(
        eq([[:warn, 'secrets', 'waived by SEC-1 (payments, until 2027-03-31) for legacyKey (Moving it to the backend)']])
      )
      expect(checks.first.fix).to(have_attributes(kind: :policy_exception, details: { ticket: 'SEC-1', expires: '2027-03-31', rule: 'secrets.forbidden' }))
      expect(checks.first.id).to(eq('policy.secrets.forbidden'))
    end

    it('should name only what an exception waives, next to the failure of the rest') do
      checks = described_class.new.call(policy: policy_with([exception('SEC-1', Date.new(2027, 3, 31), 'names' => %w[legacyKey])]), facts: { nil => facts(names: %w[legacyKey legacyToken]) })

      expect(checks.map { |check| [check.status, check.detail] }).to(
        eq(
          [
            [:fail, 'forbidden secret names: legacyToken (legacy*)'],
            [:warn, 'waived by SEC-1 (payments, until 2027-03-31) for legacyKey (Moving it to the backend)']
          ]
        )
      )
    end

    it('should quote the rule for an exception that waives it whole') do
      whole = policy_with([exception('SEC-1', Date.new(2027, 3, 31))])
      check = described_class.new.call(policy: whole, facts: { nil => facts(names: %w[legacyKey]) }).first

      expect(check.detail).to(eq('waived by SEC-1 (payments, until 2027-03-31): forbidden secret names: legacyKey (legacy*) (Moving it to the backend)'))
    end

    it('should warn about an exception that expires within 14 days, and one that has expired') do
      exceptions = [exception('SEC-1', Date.new(2027, 1, 24)), exception('SEC-2', Date.new(2027, 1, 10)), exception('SEC-3', Date.new(2027, 1, 9)), exception('SEC-4', Date.new(2027, 1, 25))]
      checks = described_class.new.call(policy: policy_with(exceptions), facts: { nil => facts(names: %w[apiKey]) })

      expect(checks.map { |check| [check.status, check.label, check.detail] }).to(
        eq(
          [
            [:pass, 'Every rule passes', '.secure-keys-policy.yml'],
            [:warn, 'Exception SEC-1', 'expires in 14 days (2027-01-24): secrets.forbidden applies again after that'],
            [:warn, 'Exception SEC-2', 'expires today (2027-01-10): secrets.forbidden applies again after that'],
            [:warn, 'Exception SEC-3', 'expired on 2027-01-09: secrets.forbidden applies again']
          ]
        )
      )
      expect(checks.last.fix.kind).to(eq(:policy_exception_expired))
      expect(checks.drop(1).map { |check| [check.id, check.subject] }).to(
        eq([%w[policy.exception_expiring SEC-1], %w[policy.exception_expiring SEC-2], %w[policy.exception_expired SEC-3]])
      )
    end

    it('should fail what an expired exception no longer covers') do
      checks = described_class.new.call(policy: policy_with([exception('SEC-3', Date.new(2027, 1, 9))]), facts: { nil => facts(names: %w[legacyKey]) })

      expect(checks.map { |check| [check.status, check.label] }).to(eq([[:fail, 'secrets'], [:warn, 'Exception SEC-3']]))
    end
  end

  describe('with a central policy from a URL') do
    def extending(pin: nil, today: Date.new(2027, 1, 10))
      extends = { 'url' => 'https://security.example.com/base.yml', 'sha256' => pin }.compact
      SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'extends' => extends }, origin: '.secure-keys-policy.yml', today:)
    end

    def base_check(policy, fetched_at)
      described_class.new.call(policy:, facts: { nil => facts }, base_fetched_at: fetched_at).first
    end

    it('should pass a copy pulled within 7 days, and warn about an older one') do
      expect(base_check(extending, Time.utc(2027, 1, 10, 8)).to_h).to(include(status: :pass, label: 'Central policy https://security.example.com/base.yml', detail: 'pulled today'))
      expect(base_check(extending, Time.utc(2027, 1, 3)).detail).to(eq('pulled 7 days ago'))

      stale = base_check(extending, Time.utc(2027, 1, 2))
      expect([stale.status, stale.detail, stale.fix.kind]).to(eq([:warn, 'pulled 8 days ago: it may have changed since', :policy_pull]))
      expect([stale.id, stale.subject]).to(eq(%w[policy.central_stale https://security.example.com/base.yml]))
    end

    it('should not warn about a pinned copy, which cannot change') do
      expect(base_check(extending(pin: 'a' * 64), Time.utc(2026, 1, 1)).status).to(eq(:pass))
    end
  end

  it('should fail an invalid policy file') do
    check = described_class.new.invalid(message: '.secure-keys-policy.yml: version: must be 1').first

    expect([check.status, check.label, check.fix.kind, check.id]).to(eq([:fail, 'Policy file', :policy_file, 'policy.file_invalid']))
  end
end
