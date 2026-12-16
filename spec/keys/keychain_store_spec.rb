require 'secure_keys/infrastructure/secrets/keychain_store'

describe(SecureKeys::Infrastructure::KeychainStore) do
  let(:framework) { instance_double(SecureKeys::Infrastructure::SecurityFramework) }
  let(:store) { described_class.new(framework:) }

  it('should delegate every operation to Security.framework with the service and account') do
    allow(framework).to(receive(:read).with(service: 'apiKey', account: 'secure-keys').and_return('value'))
    allow(framework).to(receive(:exist?).with(service: 'apiKey', account: 'secure-keys').and_return(true))
    allow(framework).to(receive(:write))
    allow(framework).to(receive(:delete).and_return(false))

    expect(store.fetch(service: 'apiKey', account: 'secure-keys')).to(eq('value'))
    expect(store.exist?(service: 'apiKey', account: 'secure-keys')).to(be(true))
    store.write(service: 'apiKey', account: 'secure-keys', value: 'new')
    expect(framework).to(have_received(:write).with(service: 'apiKey', account: 'secure-keys', value: 'new'))
    expect(store.delete(service: 'apiKey', account: 'secure-keys')).to(be(false))
  end

  it('should let Keychain errors through as SecretUnavailable, without the value') do
    allow(framework).to(receive(:write).and_raise(SecureKeys::Domain::SecretUnavailable, "Couldn't write 'apiKey' to the Keychain (OSStatus -25308)"))

    expect { store.write(service: 'apiKey', account: 'secure-keys', value: 'api-value') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable) { |error| expect(error.message).not_to(include('api-value')) })
  end
end
