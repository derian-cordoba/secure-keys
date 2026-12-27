require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Domain::Policy::Evaluation) do
  let(:violation) { SecureKeys::Domain::Policy::Violation.new(id: 'sources.ci', message: 'no', fix: :policy_source) }

  it('should add up, and pass only without violations') do
    sum = described_class.new(violations: [violation]) + described_class.new(waivers: [:waiver])

    expect([sum.violations, sum.waivers, sum.passed?]).to(eq([[violation], [:waiver], false]))
    expect(described_class.new(waivers: [:waiver])).to(be_passed)
  end
end
