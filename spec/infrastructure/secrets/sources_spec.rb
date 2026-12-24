require 'secure_keys/infrastructure/secrets/environment_secret_source'
require 'secure_keys/infrastructure/secrets/keychain_secret_source'
require_relative '../../helpers/fake_keychain_store'

describe(SecureKeys::Infrastructure::Secrets::EnvironmentSource) do
  def source(variables)
    described_class.new(variables:, delimiter: ',')
  end

  it('should fall through an empty exact-name variable to a populated normalized one') do
    expect(source('api_key' => '', 'API_KEY' => 'real').fetch(key: 'api_key')).to(eq('real'))
  end

  it('should fall through to the SECURE_KEYS_ prefixed variable when others are empty') do
    expect(source('API_KEY' => '', 'SECURE_KEYS_API_KEY' => 'prefixed').fetch(key: 'api-key')).to(eq('prefixed'))
  end

  it('should prefer the exact name over normalized and prefixed variables') do
    variables = { 'apiKey' => 'exact', 'APIKEY' => 'normalized', 'SECURE_KEYS_APIKEY' => 'prefixed' }

    expect(source(variables).fetch(key: 'apiKey')).to(eq('exact'))
  end

  it('should return nil when the key is missing everywhere') do
    expect(source({}).fetch(key: 'missing')).to(be_nil)
  end

  it('should return nil when every candidate variable is empty') do
    expect(source('TOKEN' => '', 'SECURE_KEYS_TOKEN' => '').fetch(key: 'token')).to(be_nil)
  end

  it('should return the key itself when it contains the delimiter (inline key list)') do
    expect(source({}).fetch(key: 'apiKey,token')).to(eq('apiKey,token'))
  end
end

describe(SecureKeys::Infrastructure::Secrets::KeychainSource) do
  let(:keychain) { double('keychain') }

  it('should look up the item using the configured identifier') do
    allow(keychain).to(receive(:read).with(service: 'apiKey', account: 'my-service').and_return('value'))

    expect(described_class.new(framework: keychain, identifier: 'my-service').fetch(key: 'apiKey')).to(eq('value'))
  end

  it('should return nil for a missing item so callers can report it') do
    allow(keychain).to(receive(:read).and_return(nil))

    expect(described_class.new(framework: keychain, identifier: 'svc').fetch(key: 'missing')).to(be_nil)
  end

  it('should wrap keychain failures in SecretUnavailable') do
    allow(keychain).to(receive(:read).and_raise(RuntimeError, 'locked'))

    expect { described_class.new(framework: keychain, identifier: 'svc').fetch(key: 'apiKey') }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable, /apiKey/)
    )
  end
end

describe('secret locations') do
  it('should locate Keychain entries without reading values') do
    framework = FakeKeychainStore.new({ %w[apiKey secure-keys] => 'v' })
    source = SecureKeys::Infrastructure::Secrets::KeychainSource.new(identifier: 'secure-keys', framework:)

    expect(source.locate(name: 'apiKey').to_h).to(eq(found: true, where: 'Keychain (service apiKey, account secure-keys)', tried: []))
    expect(source.locate(name: 'mapsKey').found).to(be(false))
  end

  it('should tell when a Keychain value changed, and nothing for a missing or unreadable item') do
    changed = Time.utc(2026, 9, 1)
    framework = FakeKeychainStore.new(clock: -> { changed })
    framework.write(service: 'apiKey', account: 'secure-keys', value: 'v')
    source = SecureKeys::Infrastructure::Secrets::KeychainSource.new(identifier: 'secure-keys', framework:)

    expect([source.changed_at(name: 'apiKey'), source.changed_at(name: 'mapsKey')]).to(eq([changed, nil]))

    broken = double('framework')
    allow(broken).to(receive(:modified_at).and_raise(SecureKeys::Domain::SecretUnavailable, 'OSStatus -1'))
    expect(SecureKeys::Infrastructure::Secrets::KeychainSource.new(identifier: 'x', framework: broken).changed_at(name: 'apiKey')).to(be_nil)
  end

  it('should name the environment variable that matched, skipping blank ones') do
    source = SecureKeys::Infrastructure::Secrets::EnvironmentSource.new(variables: { 'apiKey' => '', 'APIKEY' => 'v' }, delimiter: ',')

    expect(source.locate(name: 'apiKey').where).to(eq('environment variable APIKEY'))
    expect(source.locate(name: 'maps-key').tried).to(eq(%w[maps-key MAPS_KEY SECURE_KEYS_MAPS_KEY]))
  end
end
