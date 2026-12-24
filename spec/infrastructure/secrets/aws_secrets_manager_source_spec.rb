require 'json'
require 'secure_keys/domain/environments/aws_settings'
require 'secure_keys/infrastructure/secrets/aws_secrets_manager_source'

describe(SecureKeys::Infrastructure::Secrets::AwsSecretsManagerSource) do
  let(:credentials) { double('credentials', fetch: :credentials) }
  let(:client) { double('client') }
  let(:secret) { { 'apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456', 'emptyKey' => '', 'port' => 8080, 'nested' => { 'a' => 'b' } } }

  def settings(**overrides)
    SecureKeys::Domain::Environments::AwsSettings.new(secret: 'mobile/ios/production', region: 'us-east-1', **overrides)
  end

  def value(string, created_at: nil)
    SecureKeys::Infrastructure::Secrets::Aws::SecretsManagerClient::SecretValue.new(string:, created_at:)
  end

  def source(env: {}, **overrides)
    described_class.new(settings: settings(**overrides), env:, credentials:, client:)
  end

  before(:each) do
    allow(client).to(receive(:secret_value).and_return(value(JSON.generate(secret))))
  end

  it('should read every secret with a single GetSecretValue call') do
    store = source

    expect(store.fetch(key: 'apiKey')).to(eq('api-value-123'))
    expect(store.fetch(key: 'mapsKey')).to(eq('maps-value-456'))
    expect(store.fetch(key: 'port')).to(eq('8080'))
    expect(client).to(have_received(:secret_value).once.with(secret_id: 'mobile/ios/production', credentials: :credentials))
  end

  it('should return nil for an empty value, and name a missing key or a nested one') do
    expect(source.fetch(key: 'emptyKey')).to(be_nil)
    expect { source.fetch(key: 'stripeKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, "AWS secret 'mobile/ios/production' (us-east-1) has no key 'stripeKey'"))
    expect { source.fetch(key: 'nested') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /'nested' is a JSON object, not a string/))
  end

  it('should locate a secret, and say why one is not found') do
    store = source

    expect(store.locate(name: 'apiKey')).to(have_attributes(found: true, where: "AWS secret 'mobile/ios/production' (us-east-1)"))
    expect(store.locate(name: 'emptyKey')).to(have_attributes(found: false, tried: ["AWS secret 'mobile/ios/production' (us-east-1) (the key 'emptyKey' is empty)"]))
    expect(store.locate(name: 'stripeKey').tried.first).to(include("has no key 'stripeKey'"))
    expect(client).to(have_received(:secret_value).once)
  end

  it('should call AWS once when it fails, however many secrets are located') do
    allow(client).to(receive(:secret_value).and_raise(SecureKeys::Domain::SecretUnavailable, 'AWS Secrets Manager refused it'))
    store = source

    expect(%w[apiKey mapsKey].map { |name| store.locate(name:).tried }).to(eq([['AWS Secrets Manager refused it']] * 2))
    expect(client).to(have_received(:secret_value).once)
  end

  it('should refuse a value that is not a JSON object, without quoting it') do
    allow(client).to(receive(:secret_value).and_return(value('plain-secret-value')))

    expect { source.fetch(key: 'apiKey') }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable) do |error|
        expect(error.message).to(include("isn't a JSON object of names and values"))
        expect(error.message).not_to(include('plain-secret-value'))
      end
    )
  end

  it('should explain a binary secret') do
    allow(client).to(receive(:secret_value).and_return(value(nil)))

    expect { source.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /holds binary data/))
  end

  it('should take the region from AWS_REGION, and ask for one when there is none') do
    expect(source(region: nil, env: { 'AWS_REGION' => 'sa-east-1' }).locate(name: 'apiKey').where).to(include('(sa-east-1)'))

    store = described_class.new(settings: settings(region: nil), env: {})
    expect { store.fetch(key: 'apiKey') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /set region: under aws:, use the secret's ARN, or export AWS_REGION/))
  end

  it('should label itself with the secret') do
    expect(source.label).to(eq('AWS Secrets Manager mobile/ios/production'))
  end

  it('should give every name the date of the secret\'s current version, from the same call') do
    created = Time.utc(2026, 9, 1)
    allow(client).to(receive(:secret_value).and_return(value(JSON.generate(secret), created_at: created)))
    store = source

    expect([store.changed_at(name: 'apiKey'), store.changed_at(name: 'mapsKey')]).to(eq([created, created]))
    expect(store.fetch(key: 'apiKey')).to(eq('api-value-123'))
    expect(client).to(have_received(:secret_value).once)
  end

  it('should have no date when the secret cannot be read') do
    allow(client).to(receive(:secret_value).and_raise(SecureKeys::Domain::SecretUnavailable, 'refused'))

    expect(source.changed_at(name: 'apiKey')).to(be_nil)
  end
end
