require 'secure_keys/application/generate_source'
require 'secure_keys/application/validate_secret'
require 'secure_keys/infrastructure/configuration/min_length'
require 'secure_keys/infrastructure/encryption/aes_gcm'
require 'secure_keys/infrastructure/generation/source_renderer'

describe(SecureKeys::Application::GenerateSource) do
  let(:secrets) { { 'keys' => 'apiKey,github-token', 'apiKey' => 'api-value', 'github-token' => 'gh-value' } }
  let(:source) { double('source') }
  let(:writer) { double('writer', write: nil) }
  let(:renderer) { double('renderer', render: 'swift', validate_names!: nil) }
  let(:inspector) { SecureKeys::Validation::ValidateSecret.new(minimum_lengths: SecureKeys::Validation::MIN_LENGTHS, entropy_threshold: 3.0) }
  let(:use_case) do
    described_class.new(
      source:,
      cipher_factory: -> { SecureKeys::OpenSSL::Cipher.new },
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
    allow(renderer).to(receive(:render)) { |secrets:| captured = secrets }
    yield
    captured
  end

  it('should write the rendered source to the output path') do
    use_case.call(request:, output: 'out/Secrets.swift')

    expect(writer).to(have_received(:write).with(path: 'out/Secrets.swift', content: 'swift'))
  end

  it('should return the Swift property names it generated') do
    expect(use_case.call(request:, output: 'x')).to(eq(%w[apiKey githubToken]))
  end

  it('should encrypt every secret with its own key') do
    keys = rendered { use_case.call(request:, output: 'x') }.map { |entry| entry[:key] }

    expect(keys.uniq.length).to(eq(2))
    expect(keys).to(all(have_attributes(length: 32)))
  end

  it('should prefer explicit names over the identifier lookup') do
    names = rendered { use_case.call(request: request(names: ['apiKey']), output: 'x') }.map { |entry| entry[:name] }

    expect(names).to(eq(['apiKey']))
    expect(source).not_to(have_received(:fetch).with(key: 'keys'))
  end

  it('should raise SecretUnavailable without writing anything when a secret is missing') do
    secrets['keys'] = 'apiKey,missing'

    expect { use_case.call(request:, output: 'x') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /missing/))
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

    expect(rendered { use_case.call(request: request(names: ['apiKey']), output: 'x') }.first[:value]).to(eq([]))
  end
end
