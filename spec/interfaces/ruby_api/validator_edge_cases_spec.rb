require 'secure_keys/interfaces/ruby_api/validator'

describe(SecureKeys::Validation::Validator) do
  let(:validator) { described_class.new }

  def issue_types(value:, key: :someKey, options: {})
    validator.validate(key:, value:, options:).issues.map(&:type)
  end

  # MARK: non-String values

  it('should validate an Integer value instead of raising') do
    expect { validator.validate(key: :pin, value: 123_456) }.not_to(raise_error)
    expect(issue_types(value: 123_456)).to(include(:weak_secret, :too_short))
  end

  it('should treat nil as an empty value without raising') do
    expect(issue_types(value: nil)).to(eq([:empty_value]))
  end

  # MARK: weak secrets

  it('should report a single weak_secret issue even when several weak values match') do
    # given: "password123" contains both "password" and "password123"
    result = validator.validate(key: :apiKey, value: 'password123')

    # then
    weak = result.issues.select { |issue| issue.type == :weak_secret }
    expect(weak.length).to(eq(1))
    expect(weak.first.message).to(include("'password123'"))
  end

  it('should match weak values case-insensitively') do
    expect(issue_types(value: 'CHANGEME-NOW-PLEASE-1234')).to(include(:weak_secret))
  end

  # MARK: minimum length boundaries

  it('should accept a value exactly at the minimum length') do
    min = SecureKeys::Infrastructure::Configuration::MIN_LENGTHS[:password]

    expect(issue_types(key: :dbPassword, value: 'Zq9#Xk2!Lp0V'.ljust(min, 'r'))).not_to(include(:too_short))
    expect(issue_types(key: :dbPassword, value: 'Zq9#Xk2!Lp0V'[0, min - 1])).to(include(:too_short))
  end

  it('should count multibyte characters as single characters for length checks') do
    min = SecureKeys::Infrastructure::Configuration::MIN_LENGTHS[:key]

    expect(issue_types(value: 'é' * min)).not_to(include(:too_short))
  end

  it('should infer the secret key type for names containing "secret" without "api"') do
    expect(validator.validate(key: :clientSecret, value: 'Zq9Xk2Lp0V').issues.first.message).to(
      include("minimum is #{SecureKeys::Infrastructure::Configuration::MIN_LENGTHS[:secret]}")
    )
  end

  it('should infer the password key type from "pwd"') do
    expect(validator.validate(key: :dbPwd, value: 'Zq9Xk2').issues.first.message).to(
      include("minimum is #{SecureKeys::Infrastructure::Configuration::MIN_LENGTHS[:password]}")
    )
  end

  # MARK: entropy

  it('should flag both empty value and low entropy for an empty string when entropy checks are on') do
    expect(issue_types(value: '', options: { check_entropy: true })).to(include(:empty_value, :low_entropy))
  end

  # MARK: pattern options

  it('should not emit a pattern notice for a non-critical match unless warn_on_pattern is set') do
    # given: Stripe publishable keys are :medium
    value = "pk_live_#{'Zq9Xk2Lp0V' * 3}"

    expect(issue_types(value:)).not_to(include(:pattern_detected, :production_key_detected))
  end
end
