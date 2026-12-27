require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Domain::Policy::OrganizationPolicy) do
  let(:document) do
    {
      'version' => 1,
      'sources' => { 'allowed' => %w[keychain aws vault], 'ci' => %w[aws vault] },
      'secrets' => { 'forbidden' => ['*SecretKey'] },
      'generation' => { 'allow_production' => false, 'script_sandboxing' => 'required', 'redaction' => 'strict' },
      'analytics' => 'forbidden',
      'secure_keys' => { 'minimum_version' => '3.6.0' },
    }
  end

  def parse(data = document)
    described_class.parse(data:, origin: '.secure-keys-policy.yml')
  end

  def facts(**values)
    SecureKeys::Domain::Policy::Facts.new(**values)
  end

  it('should pass facts that follow every rule') do
    compliant = facts(
      backend: 'aws',
      ci: true,
      names: %w[apiKey],
      allow_production: false,
      sandbox_disabled: [],
      redaction: :strict,
      analytics: false,
      version: '3.6.0'
    )

    expect(parse.violations(compliant)).to(be_empty)
    expect { parse.enforce!(compliant) }.not_to(raise_error)
  end

  it('should report every broken rule, in one error naming the file') do
    broken = facts(
      backend: 'environment',
      ci: true,
      names: %w[stripeSecretKey],
      allow_production: true,
      sandbox_disabled: ['Debug'],
      redaction: :none,
      analytics: true,
      version: '3.5.0'
    )

    expect(parse.violations(broken).map(&:rule)).to(eq(%w[secure_keys sources sources secrets generation generation generation analytics]))
    expect(parse.violations(broken).map(&:id)).to(
      eq(
        %w[
          secure_keys.minimum_version sources.allowed sources.ci secrets.forbidden
          generation.allow_production generation.script_sandboxing generation.redaction analytics.mode
        ]
      )
    )
    expect { parse.enforce!(broken) }.to(
      raise_error(SecureKeys::Domain::Policy::PolicyViolation, /\AThe organization policy \(.secure-keys-policy.yml\) forbids this: secure-keys 3.6.0 or later is required, this is 3.5.0; source 'environment' is not allowed/)
    )
  end

  it('should skip what a command does not know') do
    expect(parse.violations(facts)).to(be_empty)
  end

  it('should say whether the build phase must stay in the script sandbox') do
    expect(parse.sandbox_required?).to(be(true))
    expect(parse('version' => 1).sandbox_required?).to(be(false))
  end

  it('should accept a minimal policy, which enforces nothing') do
    policy = parse('version' => 1)

    expect(policy.violations(facts(backend: 'environment', ci: true, names: %w[x], allow_production: true, redaction: :none, analytics: true, version: '1.0.0'))).to(be_empty)
  end

  it('should refuse an unknown version, section or key, prefixed with the file') do
    expect { parse(document.merge('version' => 2)) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, '.secure-keys-policy.yml: version: must be 1'))
    expect { parse(document.except('version')) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /version: must be 1/))
    expect { parse(document.merge('rotations' => {})) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /\A.secure-keys-policy.yml: unknown key rotations/))
    expect { parse(document.merge('generation' => { 'redacted' => true })) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, '.secure-keys-policy.yml: generation: unknown key redacted (expected allow_production, script_sandboxing, redaction)'))
    expect { parse([]) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, '.secure-keys-policy.yml: must be a mapping'))
  end
end
