require 'core/environment/ci'
require 'core/environment/keychain'
require 'core/globals/globals'

describe(SecureKeys::Core::Environment::CI) do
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

describe(SecureKeys::Core::Environment::Keychain) do
  let(:keychain) { double('keychain') }

  it('should look up the item using the configured identifier') do
    allow(keychain).to(receive(:read).with(service: 'apiKey', account: 'my-service').and_return('value'))

    expect(described_class.new(keychain:, identifier: 'my-service').fetch(key: 'apiKey')).to(eq('value'))
  end

  it('should return nil for a missing item so callers can report it') do
    allow(keychain).to(receive(:read).and_return(nil))

    expect(described_class.new(keychain:, identifier: 'svc').fetch(key: 'missing')).to(be_nil)
  end

  it('should wrap keychain failures in SecretUnavailable') do
    allow(keychain).to(receive(:read).and_raise(RuntimeError, 'locked'))

    expect { described_class.new(keychain:, identifier: 'svc').fetch(key: 'apiKey') }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable, /apiKey/)
    )
  end
end
