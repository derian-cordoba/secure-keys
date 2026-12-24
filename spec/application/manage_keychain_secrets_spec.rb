require 'secure_keys/application/manage_keychain_secrets'
require 'secure_keys/infrastructure/generation/source_renderer'
require_relative '../helpers/fake_keychain_store'

describe(SecureKeys::Application::ManageKeychainSecrets) do
  let(:store) { FakeKeychainStore.new }
  let(:names) { nil }
  let(:scope) { SecureKeys::Application::KeychainScope.new(identifier: 'secure-keys', delimiter: ',', names:) }
  let(:use_case) { described_class.new(store:, scope:, name_validator: SecureKeys::Infrastructure::Generation::SourceRenderer.new) }

  def name_list
    store.items[%w[secure-keys secure-keys]]
  end

  # MARK: add

  it('should store the value under the identifier account and create the name list') do
    expect(use_case.add(name: 'apiKey', value: 'api-value')).to(eq(:added))

    expect(store.items[%w[apiKey secure-keys]]).to(eq('api-value'))
    expect(name_list).to(eq('apiKey'))
  end

  it('should append to an existing name list with its delimiter') do
    store.write(service: 'secure-keys', account: 'secure-keys', value: 'apiKey')
    store.write(service: 'apiKey', account: 'secure-keys', value: 'api-value')

    use_case.add(name: 'githubToken', value: 'gh-value')

    expect(name_list).to(eq('apiKey,githubToken'))
  end

  it('should refuse to overwrite an existing value without update, and name no value in the error') do
    use_case.add(name: 'apiKey', value: 'old-value')

    expect { use_case.add(name: 'apiKey', value: 'new-value') }
      .to(raise_error(SecureKeys::Domain::SecretConflict) do |error|
        expect(error.message).to(include('--update'))
        expect(error.message).not_to(include('old-value', 'new-value'))
      end
         )
    expect(store.items[%w[apiKey secure-keys]]).to(eq('old-value'))
  end

  it('should replace the value with update without listing the name twice') do
    use_case.add(name: 'apiKey', value: 'old-value')

    expect(use_case.add(name: 'apiKey', value: 'new-value', update: true)).to(eq(:updated))
    expect(store.items[%w[apiKey secure-keys]]).to(eq('new-value'))
    expect(name_list).to(eq('apiKey'))
  end

  it('should reject an empty value') do
    expect { use_case.add(name: 'apiKey', value: '') }.to(raise_error(SecureKeys::Domain::SecretRejected, /empty/))
    expect(store.items).to(be_empty)
  end

  it('should reject names that are not valid Swift identifiers or contain the delimiter') do
    expect { use_case.add(name: '1password', value: 'v') }.to(raise_error(SecureKeys::Domain::InvalidSecretName))
    expect { use_case.add(name: 'a,b', value: 'v') }.to(raise_error(SecureKeys::Domain::InvalidSecretName, /delimiter/))
    expect { use_case.add(name: '  ', value: 'v') }.to(raise_error(SecureKeys::Domain::InvalidSecretName, /Missing/))
    expect(store.items).to(be_empty)
  end

  it('should reject the identifier as a secret name, since its entry holds the name list') do
    expect { use_case.add(name: 'secure-keys', value: 'api-key,testing') }
      .to(raise_error(SecureKeys::Domain::InvalidSecretName, /identifier.*name list/))
    expect(store.items).to(be_empty)
  end

  it('should refuse to remove the name list entry through a secret name') do
    use_case.add(name: 'apiKey', value: 'v')

    expect { use_case.remove(name: 'secure-keys') }.to(raise_error(SecureKeys::Domain::InvalidSecretName))
    expect(name_list).to(eq('apiKey'))
  end

  it('should reject a name that maps to the same Swift property as a listed one') do
    use_case.add(name: 'apiKey', value: 'v')

    expect { use_case.add(name: 'api-key', value: 'v') }
      .to(raise_error(SecureKeys::Domain::InvalidSecretName, /'api-key' and 'apiKey'/))
  end

  # MARK: list

  it('should list names in order and flag the ones without a stored value') do
    store.write(service: 'secure-keys', account: 'secure-keys', value: 'apiKey, githubToken')
    store.write(service: 'apiKey', account: 'secure-keys', value: 'v')

    expect(use_case.list.map { |entry| entry.to_h.except(:changed_at) }).to(eq([{ name: 'apiKey', stored: true }, { name: 'githubToken', stored: false }]))
    expect(use_case.list.map(&:changed_at)).to(match([be_a(Time), nil]))
  end

  it('should list nothing when the name list does not exist') do
    expect(use_case.list).to(be_empty)
  end

  # MARK: remove

  it('should delete the value and drop the name from the list') do
    use_case.add(name: 'apiKey', value: 'v')
    use_case.add(name: 'githubToken', value: 'v')

    use_case.remove(name: 'apiKey')

    expect(store.exist?(service: 'apiKey', account: 'secure-keys')).to(be(false))
    expect(name_list).to(eq('githubToken'))
  end

  it('should delete the name list entry when the last name is removed') do
    use_case.add(name: 'apiKey', value: 'v')

    use_case.remove(name: 'apiKey')

    expect(store.items).to(be_empty)
  end

  it('should drop a listed name even when its value is already gone') do
    store.write(service: 'secure-keys', account: 'secure-keys', value: 'apiKey,githubToken')

    use_case.remove(name: 'githubToken')

    expect(name_list).to(eq('apiKey'))
  end

  it('should raise when the secret is neither stored nor listed') do
    expect { use_case.remove(name: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /No Keychain secret named 'apiKey'/))
  end

  # MARK: keys from .secure-keys.yml

  context('with keys fixed by .secure-keys.yml') do
    let(:names) { %w[apiKey analyticsKey] }

    it('should store values without creating a name list entry') do
      use_case.add(name: 'apiKey', value: 'v')

      expect(name_list).to(be_nil)
      expect(use_case.listed?(name: 'apiKey')).to(be(true))
      expect(use_case.listed?(name: 'debugToken')).to(be(false))
    end

    it('should list the configured names') do
      use_case.add(name: 'apiKey', value: 'v')

      expect(use_case.list.map { |entry| entry.to_h.except(:changed_at) }).to(eq([{ name: 'apiKey', stored: true }, { name: 'analyticsKey', stored: false }]))
    end

    it('should raise when removing a configured name that has no stored value') do
      expect { use_case.remove(name: 'analyticsKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable))
    end
  end
end
