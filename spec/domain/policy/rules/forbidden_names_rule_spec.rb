require 'secure_keys/domain/policy/facts'
require 'secure_keys/domain/policy/rules/forbidden_names_rule'

describe(SecureKeys::Domain::Policy::Rules::ForbiddenNamesRule) do
  let(:rule) { described_class.parse('forbidden' => ['*SecretKey', 'stripe*', '{aws,gcp}Admin*']) }

  def violations(names)
    rule.violations(SecureKeys::Domain::Policy::Facts.new(names:))
  end

  it('should name each forbidden name and the pattern it matches, case-insensitively') do
    violation = violations(%w[apiKey paymentsSECRETKEY stripePublishable gcpAdminToken]).first

    expect(violation.message).to(eq('forbidden secret names: paymentsSECRETKEY (*SecretKey), stripePublishable (stripe*), gcpAdminToken ({aws,gcp}Admin*)'))
    expect(violation.details).to(eq(names: %w[paymentsSECRETKEY stripePublishable gcpAdminToken]))
  end

  it('should pass other names, and unknown names') do
    expect(violations(%w[apiKey mapsKey])).to(be_empty)
    expect(violations(nil)).to(be_empty)
    expect(described_class.parse(nil).violations(SecureKeys::Domain::Policy::Facts.new(names: %w[stripeKey]))).to(be_empty)
  end
end
