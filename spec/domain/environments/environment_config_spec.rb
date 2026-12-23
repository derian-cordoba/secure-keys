require 'secure_keys/domain/environments/environment_configuration'

describe(SecureKeys::Domain::Environments::EnvironmentConfig) do
  # MARK: Initialization

  it('should set all attributes from named parameters') do
    # given / when
    config = described_class.new(
      name: 'production',
      identifier: 'secure-keys-prod',
      delimiter: '|',
      source: 'environment',
      keys: %w[apiKey analyticsKey]
    )

    # then
    expect(config.name).to(eq('production'))
    expect(config.identifier).to(eq('secure-keys-prod'))
    expect(config.delimiter).to(eq('|'))
    expect(config.source).to(eq('environment'))
    expect(config.keys).to(eq(%w[apiKey analyticsKey]))
  end

  it('should use the default delimiter when not provided') do
    # given / when
    config = described_class.new(name: 'staging', identifier: 'secure-keys-staging')

    # then
    expect(config.delimiter).to(eq(','))
  end

  it('should default source to keychain') do
    # given / when
    config = described_class.new(name: 'development', identifier: 'secure-keys-dev')

    # then
    expect(config.source).to(eq('keychain'))
  end

  # MARK: from_hash

  it('should build from a raw YAML hash using from_hash') do
    # given
    data = {
      'identifier' => 'my-app-prod',
      'delimiter' => ',',
      'source' => 'environment',
      'keys' => %w[apiKey stripeKey]
    }

    # when
    config = described_class.from_hash(name: 'production', data:)

    # then
    expect(config.name).to(eq('production'))
    expect(config.identifier).to(eq('my-app-prod'))
    expect(config.keys).to(eq(%w[apiKey stripeKey]))
  end

  it('should fall back to sensible defaults when hash values are missing') do
    # given / when
    config = described_class.from_hash(name: 'development', data: {})

    # then
    expect(config.identifier).to(eq('secure-keys-development'))
    expect(config.delimiter).to(eq(','))
    expect(config.source).to(eq('keychain'))
    expect(config.keys).to(eq([]))
  end

  # MARK: ci_mode?

  it('should return true when source is environment') do
    # given
    config = described_class.new(
      name: 'production',
      identifier: 'prod',
      source: 'environment'
    )

    # then
    expect(config.ci_mode?).to(be(true))
  end

  it('should return false when source is keychain') do
    # given
    config = described_class.new(
      name: 'development',
      identifier: 'dev',
      source: 'keychain'
    )

    # then
    expect(config.ci_mode?).to(be(false))
  end

  # MARK: to_h

  it('should serialize all fields to a hash') do
    # given
    config = described_class.new(
      name: 'staging',
      identifier: 'secure-keys-staging',
      delimiter: ',',
      source: 'environment',
      keys: %w[apiKey]
    )

    # when
    result = config.to_h

    # then
    expect(result[:name]).to(eq('staging'))
    expect(result[:identifier]).to(eq('secure-keys-staging'))
    expect(result[:source]).to(eq('environment'))
    expect(result[:keys]).to(eq(%w[apiKey]))
  end

  # MARK: sources

  describe('source validation') do
    def build(**overrides)
      described_class.new(name: 'production', identifier: 'secure-keys-prod', **overrides)
    end

    it('should accept the source in any case') do
      expect(build(source: ' Environment ').source).to(eq('environment'))
    end

    it('should refuse an unknown source instead of falling back to the Keychain') do
      expect { build(source: 'enviroment') }
        .to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /unknown source 'enviroment' \(expected keychain, environment, command, 1password, aws, vault\)/))
    end

    it('should build a command source with its command and keys') do
      config = described_class.from_hash(
        name: 'production',
        data: { 'source' => 'command', 'command' => 'op read "op://Mobile/iOS/{name}"', 'keys' => %w[apiKey] }
      )

      expect(config.command_mode?).to(be(true))
      expect(config.ci_mode?).to(be(false))
      expect(config.command).to(eq('op read "op://Mobile/iOS/{name}"'))
      expect(config.to_h).to(include(source: 'command', command: 'op read "op://Mobile/iOS/{name}"'))
    end

    it('should require a command with {name} for a command source') do
      expect { build(source: 'command', keys: %w[apiKey]) }
        .to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /needs command: with \{name\}/))
      expect { build(source: 'command', keys: %w[apiKey], command: 'op read op://Mobile/iOS/apiKey') }
        .to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /needs command: with \{name\}/))
    end

    it('should require keys: for a command source, so it never embeds whatever a manager holds') do
      expect { build(source: 'command', command: 'op read {name}') }
        .to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /needs keys: listing the secrets to embed/))
    end

    it('should leave command out of to_h for other sources') do
      expect(build.to_h).not_to(have_key(:command))
    end
  end

  # MARK: 1password

  describe('1password source') do
    def from(data)
      described_class.from_hash(name: 'production', data: { 'source' => '1password', 'keys' => %w[apiKey] }.merge(data))
    end

    it('should read the vault, item, section, account and cli') do
      config = from('1password' => { 'vault' => 'Mobile', 'item' => 'iOS Production', 'section' => 'Keys', 'account' => 'team.1password.com', 'cli' => '/opt/op' })

      expect(config.onepassword_mode?).to(be(true))
      expect(config.onepassword.to_h).to(eq(vault: 'Mobile', item: 'iOS Production', section: 'Keys', account: 'team.1password.com', cli: '/opt/op'))
      expect(config.onepassword.path).to(eq('Mobile/iOS Production/Keys'))
    end

    it('should default cli to op and treat blank optional settings as unset') do
      settings = from('1password' => { 'vault' => 'Mobile', 'item' => 'iOS Production', 'section' => ' ' }).onepassword

      expect(settings.to_h).to(eq(vault: 'Mobile', item: 'iOS Production', section: nil, account: nil, cli: 'op'))
    end

    it('should require vault: and item:') do
      expect { from({}) }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /1password: needs vault: and item:/))
      expect { from('1password' => { 'vault' => 'Mobile' }) }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /1password: needs item:/))
      expect { from('1password' => 'Mobile') }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /must be a mapping/))
    end

    it('should require keys:') do
      expect { from('keys' => [], '1password' => { 'vault' => 'Mobile', 'item' => 'iOS Production' }) }
        .to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /reads secrets from 1Password, so it needs keys:/))
    end

    it('should ignore a 1password: block in an environment with another source') do
      config = described_class.from_hash(name: 'development', data: { 'source' => 'keychain', '1password' => 'leftover' })

      expect(config.onepassword).to(be_nil)
    end
  end
end
