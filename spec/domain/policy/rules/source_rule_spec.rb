require 'secure_keys/domain/policy/facts'
require 'secure_keys/domain/policy/rules/source_rule'

describe(SecureKeys::Domain::Policy::Rules::SourceRule) do
  let(:rule) { described_class.parse('allowed' => %w[keychain AWS vault], 'ci' => %w[aws vault]) }

  def messages(**facts)
    rule.violations(SecureKeys::Domain::Policy::Facts.new(**facts)).map(&:message)
  end

  it('should allow listed sources, case-insensitively') do
    expect(messages(backend: 'aws', ci: true)).to(be_empty)
    expect(messages(backend: 'keychain', ci: false)).to(be_empty)
  end

  it('should refuse a source outside allowed, and one CI may not use') do
    expect(messages(backend: 'command', ci: false)).to(eq(["source 'command' is not allowed (allowed: keychain, aws, vault)"]))
    expect(messages(backend: 'keychain', ci: true)).to(eq(["CI builds must read secrets from aws or vault, not 'keychain'"]))
  end

  it('should carry the allowed sources for the fix') do
    violation = rule.violations(SecureKeys::Domain::Policy::Facts.new(backend: 'environment', ci: true)).last

    expect([violation.fix, violation.details]).to(eq([:policy_source, { allowed: %w[aws vault] }]))
  end

  it('should refuse an unknown source in the policy') do
    expect { described_class.parse('allowed' => %w[keychain doppler]) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /sources.allowed: unknown source doppler \(expected keychain, environment/))
    expect { described_class.parse('ci' => 'aws') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'sources.ci: must be a list'))
  end
end
