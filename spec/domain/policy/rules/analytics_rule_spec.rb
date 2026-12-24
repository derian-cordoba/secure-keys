require 'secure_keys/domain/policy/facts'
require 'secure_keys/domain/policy/rules/analytics_rule'

describe(SecureKeys::Domain::Policy::Rules::AnalyticsRule) do
  def fixes(mode, analytics)
    described_class.parse(mode).violations(SecureKeys::Domain::Policy::Facts.new(analytics:)).map(&:fix)
  end

  it('should allow either by default') do
    expect(fixes(nil, true) + fixes(nil, false)).to(be_empty)
  end

  it('should refuse analytics when forbidden, and its absence when required') do
    expect(fixes('forbidden', true)).to(eq([:policy_analytics_off]))
    expect(fixes('forbidden', false)).to(be_empty)
    expect(fixes('required', false)).to(eq([:policy_analytics_on]))
    expect(fixes('required', nil)).to(be_empty)
  end

  it('should refuse an unknown mode') do
    expect { described_class.parse('maybe') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "analytics: must be allowed, forbidden, required, not 'maybe'"))
  end
end
