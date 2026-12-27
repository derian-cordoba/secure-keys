require 'date'
require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Domain::Policy::PolicyException) do
  let(:rule_ids) { SecureKeys::Domain::Policy::OrganizationPolicy::RULE_IDS }
  let(:entry) { { 'rule' => 'secrets.forbidden', 'reason' => 'Moving it', 'ticket' => 'SEC-1', 'owner' => 'payments', 'expires' => '2027-03-31' } }

  def exception(**fields)
    described_class.new(rule: 'secrets.forbidden', reason: 'Moving it', ticket: 'SEC-1', owner: 'payments', expires: Date.new(2027, 3, 31), **fields)
  end

  it('should apply through its expiry date, and say how many days are left') do
    expect(exception.state(today: Date.new(2027, 3, 31))).to(eq(:active))
    expect(exception.state(today: Date.new(2027, 4, 1))).to(eq(:expired))
    expect(exception.state(today: nil)).to(eq(:unknown))
    expect([exception.days_left(today: Date.new(2027, 3, 21)), exception.days_left(today: Date.new(2027, 4, 2))]).to(eq([10, -2]))
  end

  it('should be expiring only while active and inside the notice') do
    expect(exception.expiring?(today: Date.new(2027, 3, 17), notice_days: 14)).to(be(true))
    expect(exception.expiring?(today: Date.new(2027, 3, 16), notice_days: 14)).to(be(false))
    expect(exception.expiring?(today: Date.new(2027, 4, 1), notice_days: 14)).to(be(false))
  end

  it('should apply to its rule, in its targets only when it lists some') do
    expect(exception.applies_to?(rule_id: 'secrets.forbidden', target: nil)).to(be(true))
    expect(exception.applies_to?(rule_id: 'sources.ci', target: nil)).to(be(false))

    scoped = exception(rule: 'generation.redaction', targets: %w[Widget])
    expect([scoped.applies_to?(rule_id: 'generation.redaction', target: 'Widget'), scoped.applies_to?(rule_id: 'generation.redaction', target: nil)]).to(eq([true, false]))
  end

  it('should parse a quoted or an unquoted date, and refuse a scope its rule cannot have') do
    expect(described_class.parse(data: entry, key: 'exceptions[0]', rule_ids:).expires).to(eq(Date.new(2027, 3, 31)))
    expect(described_class.parse(data: entry.merge('expires' => Date.new(2027, 3, 31)), key: 'exceptions[0]', rule_ids:).expires).to(eq(Date.new(2027, 3, 31)))

    expect { described_class.parse(data: entry.merge('configurations' => %w[Debug]), key: 'exceptions[0]', rule_ids:) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /secrets.forbidden can't be scoped by configurations/))
    expect { described_class.parse_list(data: {}, rule_ids:) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'exceptions: must be a list'))
  end
end
