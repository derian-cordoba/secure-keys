require 'secure_keys/domain/policy/organization_policy'
require 'secure_keys/domain/rotation/schedule'

describe(SecureKeys::Domain::Policy::Rules::RotationRule) do
  let(:now) { Time.utc(2026, 12, 24) }

  def rule(data)
    described_class.parse(data)
  end

  def facts(**values)
    SecureKeys::Domain::Policy::Facts.new(**values)
  end

  def status(name, days, max: 90 * 86_400)
    SecureKeys::Domain::Rotation::Schedule.new(default: max).assess(name:, changed_at: days && (now - (days * 86_400)), now:)
  end

  it('should default to no cap, undated secrets allowed, enforced in doctor only') do
    defaults = rule(nil)

    expect([defaults.max_age, defaults.unknown_fails?, defaults.enforced_in_build?]).to(eq([nil, false, false]))
    expect(defaults.violations(facts(rotation_limits: { 'a' => 999 }))).to(be_empty)
  end

  it('should leave ages alone when the facts have none: only a build with enforce: build passes them') do
    expect(rule('max_age' => '90d').violations(facts(rotation_limits: { 'a' => 30 }))).to(be_empty)
  end

  it('should refuse a project limit above the cap, in any unit') do
    expect(rule('max_age' => '2min').violations(facts(rotation_limits: { 'apiKey' => 60, 'mapsKey' => 3600 })).first.message)
      .to(eq("rotation max_age is above the organization's 2min: mapsKey (1h)"))

    violations = rule('max_age' => '180d').violations(facts(rotation_limits: { 'apiKey' => 90 * 86_400, 'mapsKey' => 365 * 86_400, 'debugKey' => 300 }))

    expect(violations.map(&:to_h)).to(
      eq([{ id: 'rotation.max_age', rule: 'rotation', message: "rotation max_age is above the organization's 180d: mapsKey (365d)", fix: :policy_rotation_max_age, details: { max_age: '180d', names: ['mapsKey'] } }])
    )
  end

  it('should fail overdue secrets, and undated ones with unknown_age: fail, when it is given ages') do
    statuses = [status('apiKey', 120), status('mapsKey', 10), status('sentryDsn', nil)]

    expect(rule('enforce' => 'build').violations(facts(rotation: statuses)).map(&:message)).to(eq(['secrets are past their rotation date: apiKey (120 days old, max 90 days)']))
    expect(rule('unknown_age' => 'fail').violations(facts(rotation: statuses)).map(&:fix)).to(eq(%i[rotate_secrets policy_rotation_unknown]))
    expect(rule('unknown_age' => 'fail').violations(facts(rotation: statuses)).last.message).to(eq("the age of sentryDsn can't be known: the source keeps no change date"))
  end

  it('should refuse invalid values') do
    error = SecureKeys::Domain::Policy::InvalidPolicy

    expect { rule('max_age' => 'soon') }.to(raise_error(error, "rotation.max_age: must be a duration like 90d, 12w, 1y, 12h or 30min, not 'soon'"))
    expect { rule('enforce' => 'always') }.to(raise_error(error, "rotation.enforce: must be doctor, build, not 'always'"))
    expect { rule('unknown_age' => 'warn') }.to(raise_error(error, /rotation.unknown_age: must be allow, fail/))
    expect { rule('maximum' => '90d') }.to(raise_error(error, /rotation: unknown key maximum/))
  end

  it("should be the policy's rotation section") do
    policy = SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'rotation' => { 'max_age' => '26w', 'enforce' => 'build' } }, origin: 'p.yml')

    expect([policy.rotation.max_age, policy.rotation.enforced_in_build?]).to(eq([182 * 86_400, true]))
    expect(SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1 }, origin: 'p.yml').rotation.max_age).to(be_nil)
  end
end
