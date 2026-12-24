require 'secure_keys/domain/environments/environment_configuration'

describe(SecureKeys::Domain::Rotation::Settings) do
  def parse(data, names: %w[apiKey mapsKey])
    described_class.from_hash(environment: 'production', data:, names:)
  end

  it('should read max_age and per-key limits, in seconds') do
    expect(parse({ 'max_age' => '90d', 'keys' => { 'mapsKey' => '1y' } }).to_h).to(eq(max_age: 90 * 86_400, keys: { 'mapsKey' => 365 * 86_400 }))
    expect(parse({ 'keys' => { 'apiKey' => 30 } }).to_h).to(eq(max_age: nil, keys: { 'apiKey' => 30 * 86_400 }))
    expect(parse({ 'max_age' => '1min' }).max_age).to(eq(60))
    expect(parse(nil)).to(be_nil)
  end

  it('should refuse a bad duration, an unknown key or a name that is not embedded') do
    error = SecureKeys::Domain::Environments::ConfigurationError

    expect { parse({ 'max_age' => 'quarterly' }) }.to(raise_error(error, "Environment 'production': rotation: max_age must be a duration like 90d, 12w, 1y, 12h or 30min, not 'quarterly'"))
    expect { parse({ 'keys' => { 'apiKey' => '0d' } }) }.to(raise_error(error, /rotation: keys: apiKey must be a duration/))
    expect { parse({ 'max_age' => '90d', 'warn' => '14d' }) }.to(raise_error(error, /rotation: unknown key warn \(expected max_age, keys\)/))
    expect { parse({ 'keys' => { 'stripeKey' => '30d' } }) }.to(raise_error(error, /rotation: keys: names stripeKey, which isn't in keys:/))
    expect { parse('90d') }.to(raise_error(error, /rotation: must be a mapping/))
    expect(parse({ 'keys' => { 'anyName' => '30d' } }, names: []).keys).to(eq('anyName' => 30 * 86_400))
  end

  it('should be read from an environment of .secure-keys.yml') do
    config = SecureKeys::Domain::Environments::EnvironmentConfig.from_hash(
      name: 'production',
      data: { 'source' => 'keychain', 'keys' => %w[apiKey], 'rotation' => { 'max_age' => '12w' } }
    )

    expect(config.rotation.max_age).to(eq(84 * 86_400))
    expect(SecureKeys::Domain::Environments::EnvironmentConfig.from_hash(name: 'dev', data: {}).rotation).to(be_nil)
  end
end
