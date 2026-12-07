require 'secure_keys/application/generate_framework'
require 'secure_keys/infrastructure/encryption/aes_gcm'

describe(SecureKeys::Application::GenerateFramework) do
  let(:secrets) { { 'keys' => 'apiKey,github-token', 'apiKey' => 'api-value', 'github-token' => 'gh-value' } }
  let(:source) { double('source') }
  let(:cipher) { SecureKeys::OpenSSL::Cipher.new }
  let(:workspace) { double('workspace', prepare: nil, write: nil, clean: nil) }
  let(:framework) { double('framework', generate: nil, generate_for: nil) }
  let(:integrator) { double('integrator', configure_xcframework_to_xcodeproj: :configured) }
  let(:use_case) { described_class.new(source:, cipher:, workspace:, framework:, integrator:) }

  before(:each) do
    allow(source).to(receive(:fetch)) { |key:| secrets[key] }
  end

  def request(names: nil, configurations: [], build: true)
    SecureKeys::Application::GenerationRequest.new(
      identifier: 'keys', delimiter: ',', names:, configurations:, build:
    )
  end

  def written_secrets
    captured = nil
    allow(workspace).to(receive(:write)) { |secrets:, **| captured = secrets }
    yield
    captured
  end

  it('should resolve names from the identifier and convert them to Swift names') do
    names = written_secrets { use_case.call(request:) }.map(&:name)

    expect(names).to(eq(%w[apiKey githubToken]))
  end

  it('should prefer explicit names over the identifier lookup') do
    names = written_secrets { use_case.call(request: request(names: ['apiKey'])) }.map(&:name)

    expect(names).to(eq(['apiKey']))
    expect(source).not_to(have_received(:fetch).with(key: 'keys'))
  end

  it('should drop blank and whitespace-only names from the key list') do
    secrets['keys'] = 'apiKey, ,,  '

    expect(written_secrets { use_case.call(request:) }.map(&:name)).to(eq(['apiKey']))
  end

  it('should strip whitespace around names before fetching them') do
    secrets['keys'] = ' apiKey ,github-token'

    expect(written_secrets { use_case.call(request:) }.length).to(eq(2))
  end

  it('should raise SecretUnavailable naming the missing secret before touching the workspace') do
    secrets['keys'] = 'apiKey,missingKey'

    expect { use_case.call(request:) }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /missingKey/))
    expect(workspace).not_to(have_received(:prepare))
  end

  it('should encrypt an empty secret value instead of treating it as missing') do
    secrets['apiKey'] = ''

    written = written_secrets { use_case.call(request: request(names: ['apiKey'])) }

    expect(written.first.value).to(eq([]))
  end

  it('should clean the workspace even when the framework build fails') do
    allow(framework).to(receive(:generate).and_raise(RuntimeError, 'xcodebuild failed'))

    expect { use_case.call(request:) }.to(raise_error(RuntimeError, 'xcodebuild failed'))
    expect(workspace).to(have_received(:clean))
  end

  it('should build once per configuration in multi-configuration mode') do
    use_case.call(request: request(configurations: %w[Debug Release]))

    expect(framework).to(have_received(:generate_for).with(configuration: 'Debug'))
    expect(framework).to(have_received(:generate_for).with(configuration: 'Release'))
    expect(framework).not_to(have_received(:generate))
  end

  it('should only integrate the existing framework when build is false') do
    expect(use_case.call(request: request(build: false))).to(eq(:configured))
    expect(workspace).not_to(have_received(:prepare))
    expect(source).not_to(have_received(:fetch))
  end

  it('should write the cipher key bytes alongside the secrets') do
    written_key = nil
    allow(workspace).to(receive(:write)) { |key_bytes:, **| written_key = key_bytes }

    use_case.call(request:)

    expect(written_key).to(eq(cipher.secure_key_bytes))
  end
end
