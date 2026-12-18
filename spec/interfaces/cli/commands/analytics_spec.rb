require 'stringio'
require 'tmpdir'
require 'secure_keys/interfaces/cli/app'
require_relative '../../../helpers/fake_keychain_store'

# Runs `secure-keys analytics …` in process, with an in-memory Keychain
describe(SecureKeys::CLI::Commands::Analytics) do
  let(:keychain) { FakeKeychainStore.new }
  let(:container) do
    fake = keychain
    Class.new(SecureKeys::Bootstrap::Container) { define_method(:keychain) { fake } }.new
  end
  let(:out) { StringIO.new }
  let(:logger) { SecureKeys::Support::Logger }

  around(:each) do |example|
    Dir.mktmpdir('secure_keys_analytics_spec') { |dir| Dir.chdir(dir) { example.run } }
  end

  def analytics(*argv, env: {})
    SecureKeys::CLI::App.new(container:, out:, err: StringIO.new, env:).call(['analytics', '--no-env-file', *argv])
  end

  it('should create the salt once, without printing it, and replace it only with --force') do
    messages = []
    %i[success message warning error].each { |level| allow(logger).to(receive(level)) { |message:| messages << message } }

    expect(analytics('init')).to(eq(0))
    salt = keychain.read(service: 'secure-keys-analytics', account: 'salt')
    expect((messages + [out.string]).join).not_to(include(salt))

    expect(analytics('init')).to(eq(1))
    expect(analytics('init', '--force')).to(eq(0))
    expect(keychain.read(service: 'secure-keys-analytics', account: 'salt')).not_to(eq(salt))
  end

  it('should print the salt on request, preferring SECURE_KEYS_ANALYTICS_SALT') do
    expect(analytics('salt')).to(eq(1))

    analytics('init')
    analytics('salt')
    expect(out.string.strip).to(eq(keychain.read(service: 'secure-keys-analytics', account: 'salt')))

    out.truncate(0)
    out.rewind
    analytics('salt', env: { 'SECURE_KEYS_ANALYTICS_SALT' => 'e' * 64 })
    expect(out.string.strip).to(eq('e' * 64))
  end

  it('should turn IDs back into names from the map') do
    expect(analytics('names')).to(eq(1))
    SecureKeys::Infrastructure::Analytics::IdMap.new.write(ids: { 'apiKey' => 'sk_1111', 'mapsKey' => 'sk_2222' })

    expect(analytics('names', 'sk_2222')).to(eq(0))
    expect(out.string).to(eq("mapsKey\n"))
    expect(analytics('names', 'sk_9999')).to(eq(1))

    out.truncate(0)
    out.rewind
    analytics('names')
    expect(out.string).to(eq("sk_1111  apiKey\nsk_2222  mapsKey\n"))
  end

  it('should print help without a subcommand, and exit 1 for an unknown one') do
    expect(analytics).to(eq(0))
    expect(out.string).to(include('Usage: secure-keys analytics <init|salt|names>'))
    expect(analytics('nope')).to(eq(1))
  end
end
