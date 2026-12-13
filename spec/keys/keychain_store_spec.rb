require 'secure_keys/infrastructure/secrets/keychain_store'

describe(SecureKeys::Infrastructure::KeychainStore) do
  let(:keychain) { {} }
  let(:keychain_double) do
    double('keychain').tap do |double|
      allow(double).to(receive(:[])) { |service, account| keychain[[service, account]] }
      allow(double).to(receive(:[]=)) { |service, account, value| keychain[[service, account]] = value }
    end
  end
  let(:commands) { [] }
  let(:status) { 0 }
  let(:store) do
    described_class.new(
      keychain: keychain_double,
      command: lambda { |argv|
        commands << argv
        ['', status]
      }
    )
  end

  it('should read and write values through the keychain, not a command line') do
    store.write(service: 'apiKey', account: 'secure-keys', value: 'api-value')

    expect(store.fetch(service: 'apiKey', account: 'secure-keys')).to(eq('api-value'))
    expect(commands).to(be_empty)
  end

  it('should check existence with security, without asking for the value') do
    expect(store.exist?(service: 'apiKey', account: 'secure-keys')).to(be(true))
    expect(commands).to(eq([['/usr/bin/security', 'find-generic-password', '-s', 'apiKey', '-a', 'secure-keys']]))
  end

  it('should delete with security') do
    expect(store.delete(service: 'apiKey', account: 'secure-keys')).to(be(true))
    expect(commands).to(eq([['/usr/bin/security', 'delete-generic-password', '-s', 'apiKey', '-a', 'secure-keys']]))
  end

  context('when security reports the item is missing') do
    let(:status) { 44 }

    it('should return false') do
      expect(store.exist?(service: 'apiKey', account: 'secure-keys')).to(be(false))
      expect(store.delete(service: 'apiKey', account: 'secure-keys')).to(be(false))
    end
  end

  context('when security fails for another reason') do
    let(:status) { 51 }

    it('should raise SecretUnavailable') do
      expect { store.exist?(service: 'apiKey', account: 'secure-keys') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /exited with 51/))
      expect { store.delete(service: 'apiKey', account: 'secure-keys') }.to(raise_error(SecureKeys::Domain::SecretUnavailable))
    end
  end

  it('should wrap keychain write errors without the value') do
    allow(keychain_double).to(receive(:[]=).and_raise(RuntimeError, 'Authorization failed'))

    expect { store.write(service: 'apiKey', account: 'secure-keys', value: 'api-value') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable) { |error| expect(error.message).not_to(include('api-value')) })
  end
end
