require 'tmpdir'
require 'secure_keys/application/generate_source'
require 'secure_keys/infrastructure/generation/source_file'
require 'secure_keys/domain/analytics/settings'
require 'secure_keys/infrastructure/analytics/secret_ids'
require 'secure_keys/domain/secret_policy/validate_secret'
require 'secure_keys/infrastructure/configuration/min_length'
require 'secure_keys/infrastructure/encryption/aes_gcm'
require 'secure_keys/infrastructure/generation/source_renderer'
require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Application::GenerateSource) do
  let(:secrets) { { 'keys' => 'apiKey,github-token', 'apiKey' => 'api-value', 'github-token' => 'gh-value' } }
  let(:source) { double('source') }
  let(:writer) { double('writer', write: nil) }
  let(:renderer) { double('renderer', render: 'swift', validate_names!: nil) }
  let(:inspector) { SecureKeys::Domain::SecretPolicy::ValidateSecret.new(minimum_lengths: SecureKeys::Infrastructure::Configuration::MIN_LENGTHS, entropy_threshold: 3.0) }
  let(:use_case) do
    described_class.new(
      source:,
      cipher_factory: -> { SecureKeys::Infrastructure::Encryption::AesGcm.new },
      renderer:,
      writer:,
      inspector:
    )
  end

  before(:each) do
    allow(source).to(receive(:fetch)) { |key:| secrets[key] }
  end

  def request(names: nil, server_only: [], allow_production: false)
    SecureKeys::Application::SourceRequest.new(identifier: 'keys', delimiter: ',', names:, server_only:, allow_production:)
  end

  def rendered
    captured = nil
    allow(renderer).to(receive(:render)) { |secrets:, **| captured = secrets }
    yield
    captured
  end

  it('should refuse a name the organization policy forbids, before reading any value') do
    policy = SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'secrets' => { 'forbidden' => ['github-*'] } }, origin: 'org.yml')
    forbidden = SecureKeys::Application::SourceRequest.new(identifier: 'keys', delimiter: ',', names: nil, server_only: [], allow_production: true, policy:)

    expect { use_case.call(request: forbidden, output: 'x') }
      .to(raise_error(SecureKeys::Domain::Policy::PolicyViolation, 'The organization policy (org.yml) forbids this: forbidden secret names: github-token (github-*)'))
    expect(source).to(have_received(:fetch).once.with(key: 'keys'))
    expect(writer).not_to(have_received(:write))
  end

  it('should build a name an active exception waives, and return the waiver for the build to warn about') do
    exception = { 'rule' => 'secrets.forbidden', 'names' => ['github-token'], 'reason' => 'Migrating', 'ticket' => 'SEC-9', 'owner' => 'mobile', 'expires' => Date.new(2027, 2, 1) }
    policy = SecureKeys::Domain::Policy::OrganizationPolicy.parse(
      data: { 'version' => 1, 'secrets' => { 'forbidden' => ['github-*'] }, 'exceptions' => [exception] },
      origin: 'org.yml',
      today: Date.new(2027, 1, 10)
    )
    waived = SecureKeys::Application::SourceRequest.new(identifier: 'keys', delimiter: ',', names: nil, server_only: [], allow_production: true, policy:)

    expect(use_case.call(request: waived, output: 'x').waivers.map(&:message)).to(eq(['policy exception SEC-9 waives secrets.forbidden (github-token) until 2027-02-01: Migrating']))
    expect(writer).to(have_received(:write))
  end

  describe('with a maximum age') do
    let(:now) { Time.utc(2026, 12, 24) }
    let(:use_case) do
      described_class.new(
        source:,
        cipher_factory: -> { SecureKeys::Infrastructure::Encryption::AesGcm.new },
        renderer:,
        writer:,
        inspector:,
        clock: -> { now }
      )
    end

    before(:each) do
      allow(source).to(receive(:changed_at)) { |name:| { 'apiKey' => now - (120 * 86_400), 'github-token' => now - (5 * 86_400) }[name] }
    end

    def rotating(enforced: false, policy: nil, keys: {})
      rotation = SecureKeys::Application::RotationRequest.new(schedule: SecureKeys::Domain::Rotation::Schedule.new(default: 90 * 86_400, keys:), enforced:)
      SecureKeys::Application::SourceRequest.new(identifier: 'keys', delimiter: ',', names: nil, server_only: [], allow_production: false, policy:, rotation:)
    end

    it('should return each secret\'s age and still write the file') do
      result = use_case.call(request: rotating, output: 'x')

      expect(result.rotation.map { |status| [status.name, status.state, status.age / 86_400] }).to(eq([['apiKey', :overdue, 120], ['github-token', :ok, 5]]))
      expect(writer).to(have_received(:write))
    end

    it('should fail before reading any value when the policy enforces ages in the build') do
      policy = SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'rotation' => { 'enforce' => 'build' } }, origin: 'org.yml')

      expect { use_case.call(request: rotating(enforced: true, policy:), output: 'x') }
        .to(raise_error(SecureKeys::Domain::Policy::PolicyViolation, 'The organization policy (org.yml) forbids this: secrets are past their rotation date: apiKey (120 days old, max 90 days)'))
      expect(source).not_to(have_received(:fetch).with(key: 'apiKey'))
      expect(writer).not_to(have_received(:write))
    end

    it('should refuse a project limit above the organization\'s cap') do
      policy = SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'rotation' => { 'max_age' => '180d' } }, origin: 'org.yml')

      expect { use_case.call(request: rotating(policy:, keys: { 'github-token' => 365 * 86_400 }), output: 'x') }
        .to(raise_error(SecureKeys::Domain::Policy::PolicyViolation, /rotation max_age is above the organization's 180d: github-token \(365d\)/))
    end
  end

  it('should write the rendered source to the output path') do
    use_case.call(request:, output: 'out/Secrets.swift')

    expect(writer).to(have_received(:write).with(path: 'out/Secrets.swift', content: 'swift'))
  end

  it('should return the Swift property names it generated') do
    expect(use_case.call(request:, output: 'x').to_h).to(eq(names: %w[apiKey githubToken], written: true, rotation: [], waivers: []))
  end

  it('should encrypt every secret with its own key') do
    keys = rendered { use_case.call(request:, output: 'x') }.map(&:key)

    expect(keys.uniq.length).to(eq(2))
    expect(keys).to(all(have_attributes(length: 32)))
  end

  it('should prefer explicit names over the identifier lookup') do
    names = rendered { use_case.call(request: request(names: ['apiKey']), output: 'x') }.map(&:name)

    expect(names).to(eq(['apiKey']))
    expect(source).not_to(have_received(:fetch).with(key: 'keys'))
  end

  it('should raise SecretUnavailable without writing anything when a secret is missing') do
    secrets['keys'] = 'apiKey,missing'

    expect { use_case.call(request:, output: 'x') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /missing/))
    expect(writer).not_to(have_received(:write))
  end

  it('should raise without writing when no secret names resolve') do
    secrets.delete('keys')

    expect { use_case.call(request:, output: 'x') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, /No secret names found under 'keys'/))
    expect(writer).not_to(have_received(:write))
  end

  it('should refuse server-only secrets') do
    expect { use_case.call(request: request(server_only: ['github-token']), output: 'x') }.to(
      raise_error(SecureKeys::Domain::SecretRejected, /github-token/)
    )
    expect(writer).not_to(have_received(:write))
  end

  it('should refuse values that look like live production credentials') do
    secrets['apiKey'] = "sk_live_#{'a' * 24}"

    expect { use_case.call(request:, output: 'x') }.to(raise_error(SecureKeys::Domain::SecretRejected, /Stripe.*--allow-production/))
  end

  it('should embed production-looking values when allow_production is set') do
    secrets['apiKey'] = "sk_live_#{'a' * 24}"

    expect { use_case.call(request: request(allow_production: true), output: 'x') }.not_to(raise_error)
  end

  it('should allow non-critical pattern matches') do
    secrets['apiKey'] = "pk_live_#{'a' * 24}"

    expect { use_case.call(request:, output: 'x') }.not_to(raise_error)
  end

  it('should validate names before fetching any secret value') do
    allow(renderer).to(receive(:validate_names!).and_raise(SecureKeys::Domain::InvalidSecretName, 'bad'))

    expect { use_case.call(request: request(names: ['apiKey']), output: 'x') }.to(raise_error(SecureKeys::Domain::InvalidSecretName))
    expect(source).not_to(have_received(:fetch))
  end

  it('should encrypt an empty value instead of treating it as missing') do
    secrets['apiKey'] = ''

    expect(rendered { use_case.call(request: request(names: ['apiKey']), output: 'x') }.first.ciphertext).to(eq([]))
  end

  # MARK: unchanged builds

  context('with the previous file on disk') do
    let(:dir) { Dir.mktmpdir('secure_keys_incremental_spec') }
    let(:output) { File.join(dir, 'SecureKeys.swift') }
    let(:file) { SecureKeys::Infrastructure::Generation::SourceFile.new }
    after(:each) do
      FileUtils.rm_rf(dir)
    end

    def generate(redacted: false, analytics: nil, **request_options)
      described_class.new(
        source:,
        cipher_factory: ->(key: nil) { SecureKeys::Infrastructure::Encryption::AesGcm.new(key:) },
        renderer: SecureKeys::Infrastructure::Generation::SourceRenderer.new(redacted:),
        writer: file,
        inspector:,
        previous: file
      ).call(request: request(**request_options), output:, analytics:)
    end

    def nonces
      file.read(path: output).entries.map(&:nonce)
    end

    it('should leave the file untouched when nothing changed') do
      expect(generate.written).to(be(true))
      content = File.read(output)
      File.utime(Time.at(0), Time.at(0), output)

      expect(generate.to_h).to(eq(names: %w[apiKey githubToken], written: false, rotation: [], waivers: []))
      expect(File.read(output)).to(eq(content))
      expect(File.mtime(output)).to(eq(Time.at(0)))
    end

    it('should rewrite with fresh keys and nonces when a value changes, never reusing the old ones') do
      generate
      before = file.read(path: output)
      secrets['github-token'] = 'gh-rotated'

      expect(generate.written).to(be(true))
      after = file.read(path: output)
      expect(after.entries.map(&:nonce) & before.entries.map(&:nonce)).to(be_empty)
      expect(after.entries.map(&:key) & before.entries.map(&:key)).to(be_empty)
    end

    it('should rewrite when the names, their order or the server list change') do
      generate

      expect(generate(names: %w[github-token apiKey]).written).to(be(true))
      expect(generate(names: %w[github-token]).written).to(be(true))
      expect(generate(names: %w[github-token]).written).to(be(false))
    end

    it('should rewrite when a rendering option changes') do
      generate

      expect(generate(redacted: true).written).to(be(true))
      expect(generate(redacted: true).written).to(be(false))
    end

    it('should rewrite a file that was edited or made by another version') do
      generate
      File.write(output, File.read(output).sub(/secure-keys v[\d.]+/, 'secure-keys v0.0.1'))

      expect(generate.written).to(be(true))
      expect(File.read(output)).to(include("secure-keys v#{SecureKeys::VERSION}"))
    end

    it('should still refuse server-only and production values when the file is up to date') do
      generate

      expect { generate(server_only: ['apiKey']) }.to(raise_error(SecureKeys::Domain::SecretRejected))
    end

    it('should keep nonces stable across unchanged runs') do
      generate
      first = nonces
      generate

      expect(nonces).to(eq(first))
    end

    # MARK: analytics

    context('with analytics') do
      let(:map) { double('map', write: nil) }
      let(:hook) { SecureKeys::Domain::Analytics::Settings.new(enabled: true).hook(configuration: 'Debug') }
      let(:analytics) do
        SecureKeys::Application::AnalyticsRequest.new(hook:, ids: SecureKeys::Infrastructure::Analytics::SecretIds.new(salt: 'a' * 64), map:)
      end

      it('should give every secret its opaque ID, write the map, and report reads in the source') do
        generate(analytics:)

        ids = SecureKeys::Infrastructure::Analytics::SecretIds.new(salt: 'a' * 64).assign(%w[apiKey github-token])
        expect(map).to(have_received(:write).with(ids:))
        expect(File.read(output)).to(include(*ids.values.map { |id| "_secureKeysReport(\"#{id}\")" }))
        expect(File.read(output)).not_to(include('github-token'))
      end

      it('should assign no IDs and write no map for a configuration that is not listed') do
        inactive = SecureKeys::Application::AnalyticsRequest.new(
          hook: SecureKeys::Domain::Analytics::Settings.new(enabled: true).hook(configuration: 'Release'), ids: nil, map: nil
        )

        expect(generate(analytics: inactive).written).to(be(true))
        expect(File.read(output)).to(include('static let isActive = false'))
        expect(File.read(output)).not_to(include('_secureKeysReport("'))
      end

      it('should leave an unchanged analytics build alone, and rewrite when analytics is turned on or off') do
        expect(generate.written).to(be(true))
        expect(generate(analytics:).written).to(be(true))
        expect(generate(analytics:).written).to(be(false))
        expect(generate.written).to(be(true))
        expect(File.read(output)).not_to(include('_secureKeysReport'))
      end
    end
  end
end
