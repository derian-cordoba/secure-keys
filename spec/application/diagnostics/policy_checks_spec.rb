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

  it('should fail an invalid policy file') do
    check = described_class.new.invalid(message: '.secure-keys-policy.yml: version: must be 1').first

    expect([check.status, check.label, check.fix.kind]).to(eq([:fail, 'Policy file', :policy_file]))
  end
end
