require 'secure_keys/domain/policy/facts'
require 'secure_keys/domain/policy/rules/generation_rule'

describe(SecureKeys::Domain::Policy::Rules::GenerationRule) do
  def messages(rule, **facts)
    rule.violations(SecureKeys::Domain::Policy::Facts.new(**facts)).map(&:message)
  end

  it('should restrict nothing by default') do
    expect(messages(described_class.parse(nil), allow_production: true, sandbox_disabled: ['Debug'], redaction: :none)).to(be_empty)
  end

  it('should refuse --allow-production') do
    rule = described_class.parse('allow_production' => false)

    expect(messages(rule, allow_production: true)).to(eq(['--allow-production is not allowed']))
    expect(messages(rule, allow_production: false)).to(be_empty)
  end

  it('should refuse a disabled sandbox, naming the configurations') do
    rule = described_class.parse('script_sandboxing' => 'required')

    expect(messages(rule, sandbox_disabled: %w[Debug Release])).to(eq(['the user script sandbox must stay on (ENABLE_USER_SCRIPT_SANDBOXING is NO in Debug, Release)']))
    expect(messages(rule, sandbox_disabled: [])).to(be_empty)
  end

  it('should require at least the redaction level') do
    redacted = described_class.parse('redaction' => 'redacted')
    strict = described_class.parse('redaction' => 'STRICT')

    expect(messages(redacted, redaction: :none)).to(eq(['secrets must be generated redacted (--redacted), not none']))
    expect(messages(redacted, redaction: :strict)).to(be_empty)
    expect(messages(strict, redaction: :redacted)).to(eq(['secrets must be generated strict (--strict), not redacted']))
    expect(messages(strict, redaction: nil)).to(be_empty)
  end

  it('should refuse invalid values') do
    expect { described_class.parse('allow_production' => 'no') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'generation.allow_production: must be true or false'))
    expect { described_class.parse('script_sandboxing' => 'on') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "generation.script_sandboxing: must be optional, required, not 'on'"))
  end
end
