require 'date'
require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Domain::Policy::ExceptionPolicy) do
  let(:today) { Date.new(2027, 1, 1) }

  def exception(rule: 'secrets.forbidden', expires: Date.new(2027, 3, 1))
    SecureKeys::Domain::Policy::PolicyException.new(rule:, reason: 'Moving it', ticket: 'SEC-1', owner: 'payments', expires:)
  end

  it('should allow local exceptions with no limit by default') do
    expect(described_class.new).to(have_attributes(local_allowed?: true, max_days: nil, not_waivable: []))
    expect { described_class.new.check!(exceptions: [exception(expires: Date.new(2030, 1, 1))], today:) }.not_to(raise_error)
  end

  it('should refuse an exception to a rule that cannot be waived, or one that lasts too long') do
    policy = described_class.new(max_days: 90, not_waivable: %w[secure_keys.minimum_version])

    expect { policy.check!(exceptions: [exception(rule: 'secure_keys.minimum_version')], today:) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /SEC-1 waives secure_keys.minimum_version, which the policy says can't be waived/))
    expect { policy.check!(exceptions: [exception(expires: Date.new(2027, 4, 2))], today:) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /more than 90 days from today/))
    expect { policy.check!(exceptions: [exception(expires: Date.new(2027, 4, 1))], today:) }.not_to(raise_error)
    expect { policy.check!(exceptions: [exception(expires: Date.new(2030, 1, 1))], today: nil) }.not_to(raise_error)
  end

  it('should parse its section strictly') do
    rule_ids = SecureKeys::Domain::Policy::OrganizationPolicy::RULE_IDS

    expect(described_class.parse(data: { 'local' => 'forbidden', 'max_days' => 30 }, rule_ids:)).to(have_attributes(local_allowed?: false, max_days: 30))
    expect { described_class.parse(data: { 'max_days' => 0 }, rule_ids:) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /max_days: must be a whole number/))
    expect { described_class.parse(data: { 'not_waivable' => %w[secrets.everything] }, rule_ids:) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /unknown rule secrets.everything/))
  end
end
