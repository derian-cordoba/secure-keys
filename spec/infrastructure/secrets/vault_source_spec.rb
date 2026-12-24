require 'secure_keys/domain/environments/vault_settings'
require 'secure_keys/infrastructure/secrets/vault_source'

describe(SecureKeys::Infrastructure::Secrets::VaultSource) do
  let(:client) { double('client') }
  let(:tokens) { double('tokens', fetch: 'hvs.token', origin: 'VAULT_TOKEN') }
  let(:data) { { 'apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456', 'emptyKey' => '', 'nested' => [1] } }

  def source(env: {}, **overrides)
    settings = SecureKeys::Domain::Environments::VaultSettings.new(path: 'mobile/ios/production', address: 'https://vault.example.com', **overrides)
    described_class.new(settings:, env:, client:, tokens:)
  end

  before(:each) do
    allow(client).to(receive(:get).and_return('data' => { 'data' => data }))
  end

  it('should read every secret with a single call') do
    store = source

    expect(store.fetch(key: 'apiKey')).to(eq('api-value-123'))
    expect(store.fetch(key: 'mapsKey')).to(eq('maps-value-456'))
    expect(client).to(have_received(:get).once.with(path: 'secret/data/mobile/ios/production', token: 'hvs.token'))
  end

  it('should return nil for an empty value, and name a missing or nested key') do
    expect(source.fetch(key: 'emptyKey')).to(be_nil)
    expect { source.fetch(key: 'stripeKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, "Vault secret secret/mobile/ios/production has no key 'stripeKey'"))
    expect { source.fetch(key: 'nested') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /'nested' is a JSON array, not a string/))
  end

  it('should locate secrets with one call, and keep a failure') do
    allow(client).to(receive(:get).and_raise(SecureKeys::Infrastructure::Secrets::Vault::Failure.new(status: 403, message: 'permission denied')))
    store = source

    expect(%w[apiKey mapsKey].map { |name| store.locate(name:).tried }).to(
      eq([['Vault refused secret/mobile/ios/production with VAULT_TOKEN (HTTP 403: permission denied)']] * 2)
    )
    expect(client).to(have_received(:get).once)
  end

  it('should name the namespace from VAULT_NAMESPACE, and label itself') do
    expect(source(env: { 'VAULT_NAMESPACE' => 'admin' }).locate(name: 'apiKey').where).to(eq('Vault secret secret/mobile/ios/production (namespace admin)'))
    expect(source.label).to(eq('Vault secret/mobile/ios/production'))
  end

  it('should ask for an address when there is none') do
    settings = SecureKeys::Domain::Environments::VaultSettings.new(path: 'mobile')

    expect { described_class.new(settings:, env: {}).fetch(key: 'apiKey') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, 'Vault secret secret/mobile: set address: under vault:, or export VAULT_ADDR'))
  end

  it('should give every name the date of the current version, from the same call') do
    allow(client).to(receive(:get).and_return('data' => { 'data' => data, 'metadata' => { 'created_time' => '2026-09-01T00:00:00Z' } }))
    store = source

    expect(store.changed_at(name: 'apiKey')).to(eq(Time.utc(2026, 9, 1)))
    expect(store.fetch(key: 'apiKey')).to(eq('api-value-123'))
    expect(client).to(have_received(:get).once)
  end
end
