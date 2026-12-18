require 'secure_keys/domain/secrets/encrypted_secret'
require 'secure_keys/infrastructure/generation/source_renderer'
require 'secure_keys/domain/analytics/settings'
require 'secure_keys/infrastructure/encryption/aes_gcm'

describe(SecureKeys::Infrastructure::Generation::SourceRenderer) do
  let(:renderer) { described_class.new }

  def secret(name, value = 'value')
    cipher = SecureKeys::Infrastructure::Encryption::AesGcm.new
    SecureKeys::Domain::EncryptedSecret.from_encryption(name:, encryption: cipher.encrypt(value:), key: cipher.secure_key_bytes)
  end

  def hex(bytes)
    bytes.map { |byte| format('0x%02x', byte) }.join(', ')
  end

  # Parse every `private let _skNx: [UInt8] = [...]` share from the rendered source
  def shares(source)
    source.scan(/private let (_sk\d+[ab]): \[UInt8\] = \[(.*?)\]/m).to_h.transform_values do |body|
      body.scan(/0x(\h\h)/).flatten.map { |byte| byte.to_i(16) }
    end
  end

  # MARK: shape

  it('should expose secrets as static properties of a caseless enum') do
    source = renderer.render(secrets: [secret('apiKey')])

    expect(source).to(include('internal enum SecureKeys {', 'internal static var `apiKey`: String {'))
    expect(source).not_to(match(/^\s*case /))
  end

  it('should honour the access level and type name') do
    source = described_class.new(access_level: 'public', type_name: 'AppSecrets').render(secrets: [secret('apiKey')])

    expect(source).to(include('public enum AppSecrets {', 'public static var `apiKey`: String {'))
    expect(source).to(include('public func key(for keyPath: KeyPath<AppSecrets.Type, String>) -> String {', 'AppSecrets.self[keyPath: keyPath]'))
  end

  it('should expose key(for:) and key(_:) helpers that take a key path to a namespace property') do
    source = renderer.render(secrets: [secret('apiKey')])

    expect(source).to(
      include(
        'internal func key(for keyPath: KeyPath<SecureKeys.Type, String>) -> String {',
        'internal func key(_ keyPath: KeyPath<SecureKeys.Type, String>) -> String {'
      )
    )
  end

  # MARK: redacted mode

  context('when redacted') do
    let(:renderer) { described_class.new(redacted: true) }

    it('should expose values as the nested Secret type with key-path helpers returning it') do
      source = renderer.render(secrets: [secret('apiKey')])

      expect(source).to(
        include(
          'internal static var `apiKey`: Secret {',
          'internal struct Secret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable, Sendable {',
          'internal func key(for keyPath: KeyPath<SecureKeys.Type, SecureKeys.Secret>) -> SecureKeys.Secret {'
        )
      )
      expect(source).not_to(include('KeyPath<SecureKeys.Type, String>'))
    end

    it('should import os and add deprecated print, interpolation and logging guards') do
      source = renderer.render(secrets: [secret('apiKey')])

      expect(source).to(include('import os', 'extension DefaultStringInterpolation', 'extension OSLogInterpolation', 'internal func print(_ secret: SecureKeys.Secret'))
      expect(source.scan('@available(*, deprecated').size).to(eq(4))
    end

    it('should reserve the name Secret only in redacted mode') do
      expect { renderer.render(secrets: [secret('Secret')]) }.to(raise_error(SecureKeys::Domain::InvalidSecretName))
      expect(described_class.new.render(secrets: [secret('Secret')])).to(include('static var `Secret`: String'))
    end

    it('should fill every template placeholder') do
      expect(renderer.render(secrets: [secret('apiKey')])).not_to(include('<#'))
    end
  end

  it('should not import os or define Secret by default') do
    source = renderer.render(secrets: [secret('apiKey')])

    expect(source).not_to(include('import os', 'struct Secret'))
  end

  it('should render an empty namespace when there are no secrets') do
    expect(renderer.render(secrets: [])).to(include('internal enum SecureKeys {'))
  end

  it('should backtick property names so Swift keywords are valid') do
    expect(renderer.render(secrets: [secret('default')])).to(include('static var `default`: String'))
  end

  it('should carry no descriptive failure strings') do
    expect(renderer.render(secrets: [secret('apiKey')])).to(include('fatalError()'))
  end

  # MARK: templates

  it('should fill every template placeholder') do
    expect(renderer.render(secrets: [secret('apiKey'), secret('token')])).not_to(include('<#'))
  end

  it('should fill placeholders in a single pass so substituted text is never expanded again') do
    source = renderer.send(:fill, "<#first#> <#second#>\n", first: '<#second#>', second: 'x')

    expect(source).to(eq("<#second#> x\n"))
  end

  it('should indent multi-line values like the line holding the placeholder') do
    expect(renderer.send(:fill, "    let a = <#value#>\n", value: "[\n    1\n]")).to(eq("    let a = [\n        1\n    ]\n"))
  end

  # MARK: key splitting

  it('should never write a key contiguously, only as two shares that XOR back to it') do
    entry = secret('apiKey')
    source = renderer.render(secrets: [entry])
    parsed = shares(source)

    expect(source).not_to(include(hex(entry.key)))
    expect(parsed['_sk0a'].zip(parsed['_sk0b']).map { |a, b| a ^ b }).to(eq(entry.key))
  end

  it('should use a different mask on every render') do
    entry = secret('apiKey')

    expect(shares(renderer.render(secrets: [entry]))['_sk0a']).not_to(eq(shares(renderer.render(secrets: [entry]))['_sk0a']))
  end

  # MARK: validation

  it('should reject names that are not Swift identifiers') do
    expect { renderer.render(secrets: [secret('1password'), secret('has.dot')]) }.to(
      raise_error(SecureKeys::Domain::InvalidSecretName, /1password, has\.dot/)
    )
  end

  it('should reject names Swift cannot use for a property even with backticks') do
    %w[self Type init].each do |name|
      expect { renderer.render(secrets: [secret(name)]) }.to(raise_error(SecureKeys::Domain::InvalidSecretName))
    end
  end

  it('should reject duplicate property names') do
    expect { renderer.render(secrets: [secret('apiKey'), secret('apiKey')]) }.to(
      raise_error(SecureKeys::Domain::InvalidSecretName, /same Swift property: apiKey/)
    )
  end

  it('should reject an unsupported access level or type name') do
    expect { described_class.new(access_level: 'open') }.to(raise_error(SecureKeys::Domain::InvalidSecretName))
    expect { described_class.new(type_name: 'Bad Name') }.to(raise_error(SecureKeys::Domain::InvalidSecretName))
  end

  # MARK: analytics

  context('with analytics') do
    let(:hook) { SecureKeys::Domain::Analytics::Settings.new(enabled: true).hook(configuration: 'Debug') }

    def with_id(entry, id)
      entry.with(access_id: id)
    end

    it('should add no analytics code without a hook') do
      source = described_class.new.render(secrets: [secret('apiKey', 'v')])

      expect(source).not_to(include('_secureKeysReport', 'AnalyticsReporter', 'import os', 'Access('))
    end

    it('should report each read by ID through the generated protocol and registry') do
      source = described_class.new.render(secrets: [with_id(secret('apiKey', 'v'), 'sk_0001')], analytics: hook)

      expect(source).to(
        include(
          '_secureKeysReport("sk_0001")',
          'protocol SecureKeysAnalyticsReporter: Sendable',
          'protocol SecureKeysAnalyticsPolicy: Sendable',
          'static func configure(reporter: any Reporter, policy: any Policy = defaultPolicy())',
          'final class LocalReporter',
          'static let eventName = "secure_keys_access"',
          'FirstReadPolicy()',
          '#if canImport(FirebaseAnalytics)',
          'struct FirebaseReporter: Reporter',
          'import os'
        )
      )
    end

    it('should require an ID for every secret, and keep only plain words of the configuration name') do
      expect { described_class.new.render(secrets: [secret('apiKey', 'v')], analytics: hook) }.to(raise_error(ArgumentError, /access_id/))

      odd = SecureKeys::Domain::Analytics::Settings.new(enabled: true).hook(configuration: 'Debug"); evil("')
      source = described_class.new.render(secrets: [with_id(secret('apiKey', 'v'), 'sk_1')], analytics: odd)
      expect(source).to(include('static let buildConfiguration = "Debug evil"'))
    end

    it('should give an inactive hook the same API without any report call or ID') do
      inactive = SecureKeys::Domain::Analytics::Settings.new(enabled: true).hook(configuration: 'Release')
      source = described_class.new.render(secrets: [secret('apiKey', 'v')], analytics: inactive)

      expect(source).to(include('static let isActive = false', 'static func configure(reporter:', 'struct FirebaseReporter'))
      expect(source).not_to(include('_secureKeysReport("'))
    end

    it('should make the configured report cadence the default policy') do
      every = SecureKeys::Domain::Analytics::Settings.new(enabled: true, report: :every_read, sample_rate: 0.25).hook(configuration: 'Debug')
      source = described_class.new.render(secrets: [with_id(secret('apiKey', 'v'), 'sk_1')], analytics: every)

      expect(source).to(include('EveryReadPolicy(sampleRate: 0.25)', '25% of reads are reported'))
    end

    it('should name the protocol after --type-name') do
      source = described_class.new(type_name: 'AppSecrets').render(secrets: [with_id(secret('apiKey', 'v'), 'sk_1')], analytics: hook)

      expect(source).to(include('protocol AppSecretsAnalyticsReporter', 'AppSecrets.Analytics.tracker.record('))
    end
  end
end
