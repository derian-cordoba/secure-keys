require 'secure_keys/domain/environments/vault_settings'
require 'secure_keys/infrastructure/secrets/vault/kv_reader'

describe(SecureKeys::Infrastructure::Secrets::Vault::KvReader) do
  let(:client) { double('client') }

  def settings(**overrides)
    SecureKeys::Domain::Environments::VaultSettings.new(path: 'mobile/ios', mount: 'kv', **overrides)
  end

  it('should read KV v2 from <mount>/data/<path>') do
    allow(client).to(receive(:get).and_return('data' => { 'data' => { 'apiKey' => 'v' }, 'metadata' => {} }))

    expect(described_class.new(client:).read(settings: settings, token: 't')).to(eq('apiKey' => 'v'))
    expect(client).to(have_received(:get).with(path: 'kv/data/mobile/ios', token: 't'))
  end

  it('should read KV v1 from <mount>/<path>') do
    allow(client).to(receive(:get).and_return('data' => { 'apiKey' => 'v' }))

    expect(described_class.new(client:).read(settings: settings(kv_version: 1), token: 't')).to(eq('apiKey' => 'v'))
    expect(client).to(have_received(:get).with(path: 'kv/mobile/ios', token: 't'))
  end

  it('should explain a secret without data, such as a deleted version') do
    allow(client).to(receive(:get).and_return('data' => { 'data' => nil }))

    expect { described_class.new(client:).read(settings: settings, token: 't') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, 'Vault secret kv/mobile/ios has no data (deleted, or not a KV v2 secret?)'))
  end
end
