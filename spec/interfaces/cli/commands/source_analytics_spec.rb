require 'stringio'
require 'tmpdir'
require 'secure_keys/interfaces/cli/app'
require_relative '../../../helpers/fake_keychain_store'

# `secure-keys source` with analytics on and no salt, in process, so a salt in the real Keychain can't hide it
describe('secure-keys source with analytics and no salt') do
  let(:container) do
    keychain = FakeKeychainStore.new
    Class.new(SecureKeys::Bootstrap::Container) { define_method(:keychain) { keychain } }.new
  end
  let(:env) { { 'SECURE_KEYS_CI' => 'true', 'SECURE_KEYS_IDENTIFIER' => 'apiKey,mapsKey', 'APIKEY' => 'a', 'MAPSKEY' => 'm', 'CONFIGURATION' => 'Debug' } }
  let(:logger) { SecureKeys::Support::Logger }

  around(:each) do |example|
    Dir.mktmpdir('secure_keys_source_analytics_spec') { |dir| Dir.chdir(dir) { example.run } }
  end

  it('should stop the build with the fix instead of generating without the hook') do
    File.write('.secure-keys.yml', "analytics:\n  enabled: true\n")
    allow(logger).to(receive(:error))

    status = SecureKeys::CLI::App.new(container:, out: StringIO.new, err: StringIO.new, env:).call(%w[source --no-env-file])

    expect(status).to(eq(1))
    expect(logger).to(have_received(:error).with(message: /Analytics is on for Debug builds but there is no salt.*analytics init/))
    expect(File.exist?('.secure-keys/Generated/SecureKeys.swift')).to(be(false))
  end
end
