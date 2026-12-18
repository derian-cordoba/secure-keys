require 'tmpdir'
require 'secure_keys/infrastructure/analytics/salt_store'
require 'secure_keys/infrastructure/analytics/secret_ids'
require 'secure_keys/infrastructure/analytics/id_map'
require_relative '../../helpers/fake_keychain_store'

describe(SecureKeys::Infrastructure::Analytics::SaltStore) do
  let(:keychain) { FakeKeychainStore.new }
  let(:env) { {} }
  let(:store) { described_class.new(framework: keychain, env:) }

  it('should create a random 64-character salt in the Keychain, and refuse to replace it without force') do
    expect(store.source).to(be_nil)
    store.create
    salt = store.fetch

    expect([salt.length, store.source]).to(eq([64, :keychain]))
    expect { store.create }.to(raise_error(SecureKeys::Domain::SecretConflict, /--force/))
    expect(store.fetch).to(eq(salt))

    store.create(force: true)
    expect(store.fetch).not_to(eq(salt))
  end

  it('should prefer SECURE_KEYS_ANALYTICS_SALT, as in CI') do
    store.create
    env['SECURE_KEYS_ANALYTICS_SALT'] = 'c' * 64

    expect([store.fetch, store.source]).to(eq(['c' * 64, :environment]))
  end
end

describe(SecureKeys::Infrastructure::Analytics::SecretIds) do
  let(:ids) { described_class.new(salt: 'a' * 64) }

  it('should derive a stable opaque ID that depends on the salt and never contains the name') do
    id = ids.id_for('apiKey')

    expect(id).to(match(/\Ask_\h{16}\z/))
    expect(described_class.new(salt: 'a' * 64).id_for('apiKey')).to(eq(id))
    expect(described_class.new(salt: 'b' * 64).id_for('apiKey')).not_to(eq(id))
    expect(id).not_to(include('apiKey'))
  end

  it('should assign an ID to every name, and refuse a short salt') do
    expect(ids.assign(%w[apiKey mapsKey]).keys).to(eq(%w[apiKey mapsKey]))
    expect { described_class.new(salt: 'short') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /too short/))
  end
end

describe(SecureKeys::Infrastructure::Analytics::IdMap) do
  around(:each) do |example|
    Dir.mktmpdir('secure_keys_id_map_spec') { |dir| Dir.chdir(dir) { example.run } }
  end

  let(:map) { described_class.new }

  it('should write ID => name to a 0600 file inside the git-ignored .secure-keys folder, and read it back') do
    expect(map.read).to(be_nil)

    map.write(ids: { 'mapsKey' => 'sk_2', 'apiKey' => 'sk_1' })

    expect(map.read).to(eq('sk_1' => 'apiKey', 'sk_2' => 'mapsKey'))
    expect(File.stat(map.path).mode & 0o777).to(eq(0o600))
    expect(File.read('.secure-keys/.gitignore')).to(eq("*\n"))
  end
end
