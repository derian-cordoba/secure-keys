require 'secure_keys/domain/policy/organization_policy'

# A repository's policy that extends a central one: every rule at its strictest
describe(SecureKeys::Domain::Policy::PolicyMerge) do
  def policy(origin, **sections)
    SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1 }.merge(sections.transform_keys(&:to_s)), origin:)
  end

  def merge(base = {}, local = {})
    described_class.call(base: policy('base.yml', **base), local: policy('.secure-keys-policy.yml', **local))
  end

  def rule(merged, type)
    merged.rules.find { |candidate| candidate.is_a?(SecureKeys::Domain::Policy::Rules.const_get(type)) }
  end

  def facts(**values)
    SecureKeys::Domain::Policy::Facts.new(**values)
  end

  it('should name both files') do
    expect(merge.origin).to(eq('.secure-keys-policy.yml (extends base.yml)'))
  end

  it('should keep every rule of an empty pair as permissive as either') do
    expect(merge.violations(facts(backend: 'environment', ci: true, names: %w[x], allow_production: true, redaction: :none, analytics: true, version: '1.0.0'))).to(be_empty)
  end

  it('should allow only the sources both allow, absent meaning any') do
    merged = rule(merge({ sources: { 'allowed' => %w[keychain aws vault] } }, { sources: { 'allowed' => %w[aws vault command], 'ci' => %w[vault] } }), :SourceRule)

    expect([merged.allowed, merged.ci]).to(eq([%w[aws vault], %w[vault]]))
  end

  it('should refuse two source lists with nothing in common, naming both files') do
    expect { merge({ sources: { 'allowed' => %w[aws] } }, { sources: { 'allowed' => %w[vault] } }) }
      .to(raise_error(
        SecureKeys::Domain::Policy::InvalidPolicy,
        '.secure-keys-policy.yml (extends base.yml): sources.allowed: the policies allow no source in common (aws and vault)'
      )
         )
  end

  it('should forbid the names either forbids') do
    merged = merge({ secrets: { 'forbidden' => %w[stripe*] } }, { secrets: { 'forbidden' => %w[legacy* stripe*] } })

    expect(rule(merged, :ForbiddenNamesRule).patterns).to(eq(%w[stripe* legacy*]))
    expect(merged.violations(facts(names: %w[legacyKey stripeKey apiKey])).first.details).to(eq(names: %w[legacyKey stripeKey]))
  end

  it('should keep the stricter generation setting from either file') do
    merged = rule(merge({ generation: { 'allow_production' => false, 'redaction' => 'redacted' } }, { generation: { 'script_sandboxing' => 'required', 'redaction' => 'none' } }), :GenerationRule)

    expect([merged.allow_production, merged.sandboxing, merged.redaction]).to(eq([false, 'required', 'redacted']))
    expect(rule(merge({ generation: { 'redaction' => 'redacted' } }, { generation: { 'redaction' => 'strict' } }), :GenerationRule).redaction).to(eq('strict'))
  end

  it('should not let a repository loosen the base by setting the permissive value') do
    merged = merge({ generation: { 'allow_production' => false, 'script_sandboxing' => 'required' } }, { generation: { 'allow_production' => true, 'script_sandboxing' => 'optional' } })

    expect(merged.violations(facts(allow_production: true, sandbox_disabled: ['Debug'])).map(&:id)).to(eq(%w[generation.allow_production generation.script_sandboxing]))
  end

  it('should take the analytics mode that is not allowed, and refuse forbidden against required') do
    expect(rule(merge({ analytics: 'required' }, {}), :AnalyticsRule).mode).to(eq('required'))
    expect(rule(merge({}, { analytics: 'forbidden' }), :AnalyticsRule).mode).to(eq('forbidden'))
    expect { merge({ analytics: 'forbidden' }, { analytics: 'required' }) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /analytics: one policy forbids analytics and the other requires it/))
  end

  it('should cap rotation at the shorter max_age and fail wherever either fails') do
    merged = rule(merge({ rotation: { 'max_age' => '180d', 'enforce' => 'build' } }, { rotation: { 'max_age' => '90d', 'unknown_age' => 'fail' } }), :RotationRule)

    expect([merged.max_age, merged.unknown_fails?, merged.enforced_in_build?]).to(eq([90 * 86_400, true, true]))
    expect(rule(merge({}, { rotation: { 'max_age' => '30d' } }), :RotationRule).max_age).to(eq(30 * 86_400))
  end

  it('should require the later minimum version') do
    expect(rule(merge({ secure_keys: { 'minimum_version' => '3.10.0' } }, { secure_keys: { 'minimum_version' => '3.9.1' } }), :VersionRule).minimum).to(eq('3.10.0'))
    expect(rule(merge({}, { secure_keys: { 'minimum_version' => '3.6.0' } }), :VersionRule).minimum).to(eq('3.6.0'))
  end

  it('should report what breaks the merged policy under the combined origin') do
    merged = merge({ secrets: { 'forbidden' => %w[stripe*] } })

    expect { merged.enforce!(facts(names: %w[stripeKey])) }
      .to(raise_error(SecureKeys::Domain::Policy::PolicyViolation, 'The organization policy (.secure-keys-policy.yml (extends base.yml)) forbids this: forbidden secret names: stripeKey (stripe*)'))
  end
end
