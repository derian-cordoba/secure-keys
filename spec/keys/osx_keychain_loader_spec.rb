require 'tmpdir'
require 'secure_keys/infrastructure/secrets/osx_keychain_loader'
require 'secure_keys/infrastructure/secrets/keychain_store'

describe(SecureKeys::Infrastructure::OSXKeychainLoader) do
  let(:home) { Dir.mktmpdir('secure_keys_inline_home') }
  let(:variables) { {} }

  after(:each) do
    FileUtils.rm_rf(home)
  end

  def loader(ruby: '/Users/me/.rbenv/versions/3.3.6/bin/ruby', loader: -> { :keychain })
    described_class.new(variables:, home:, ruby:, loader:)
  end

  it('should give each Ruby executable its own private RubyInline root') do
    rbenv = loader.inline_root
    homebrew = loader(ruby: '/opt/homebrew/Cellar/ruby@3.3/3.3.14/bin/ruby').inline_root

    expect(rbenv).not_to(eq(homebrew))
    expect(rbenv).to(start_with(File.join(home, '.ruby_inline', 'secure-keys', "#{RUBY_VERSION}-")))
    expect(File.stat(rbenv).mode & 0o777).to(eq(0o700))
  end

  it('should set INLINEDIR before loading osx_keychain') do
    seen = nil
    keychain = loader(
      loader: lambda {
        seen = variables['INLINEDIR']
        :keychain
      }
    ).load

    expect(keychain).to(eq(:keychain))
    expect(seen).to(eq(loader.inline_root))
  end

  it('should keep an INLINEDIR the user already set') do
    variables['INLINEDIR'] = '/custom/inline'

    loader.load

    expect(variables['INLINEDIR']).to(eq('/custom/inline'))
  end

  it('should turn a bundle built by another Ruby into SecretUnavailable instead of a crash') do
    failing = loader(loader: -> { raise LoadError, "linked to incompatible /opt/homebrew/lib/libruby.3.3.dylib - x.bundle\nmore" })

    expect { failing.load }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable) do |error|
        expect(error.message).to(include('LoadError: linked to incompatible', 'Delete'))
        expect(error.message).not_to(include('more'))
      end
    )
  end

  it('should let the KeychainStore report the loader error rather than a generic one') do
    store = SecureKeys::Infrastructure::KeychainStore.new
    allow(SecureKeys::Infrastructure::OSXKeychainLoader).to(receive(:new).and_return(loader(loader: -> { raise LoadError, 'incompatible' })))

    expect { store.fetch(service: 'apiKey', account: 'secure-keys') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, /Keychain extension/))
  end
end
