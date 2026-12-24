require 'json'
require 'secure_keys/infrastructure/secrets/aws/credentials'
require 'secure_keys/infrastructure/secrets/aws/secrets_manager_client'

describe(SecureKeys::Infrastructure::Secrets::Aws::SecretsManagerClient) do
  let(:http) { double('http') }
  let(:credentials) { SecureKeys::Infrastructure::Secrets::Aws::Credentials.new(access_key_id: 'ASIA', secret_access_key: 's', session_token: 't', origin: 'role arn:x') }
  let(:clock) { -> { Time.utc(2026, 12, 23, 10, 0, 0) } }

  def response(status: 200, body: JSON.generate('Name' => 'mobile', 'SecretString' => '{"apiKey":"v"}'))
    SecureKeys::Infrastructure::Http::Client::Response.new(status:, body:, headers: {})
  end

  def client(**options)
    described_class.new(region: 'us-east-1', http:, clock:, **options)
  end

  it('should call GetSecretValue, signed, at the regional endpoint') do
    allow(http).to(receive(:call).and_return(response))

    expect(client.secret_string(secret_id: 'mobile/ios', credentials:)).to(eq('{"apiKey":"v"}'))
    expect(http).to(have_received(:call)) do |url:, headers:, body:|
      expect(url).to(eq('https://secretsmanager.us-east-1.amazonaws.com/'))
      expect(JSON.parse(body)).to(eq('SecretId' => 'mobile/ios'))
      expect(headers).to(include('x-amz-target' => 'secretsmanager.GetSecretValue', 'content-type' => 'application/x-amz-json-1.1', 'x-amz-security-token' => 't'))
      expect(headers['authorization']).to(start_with('AWS4-HMAC-SHA256 Credential=ASIA/20261223/us-east-1/secretsmanager/aws4_request'))
    end
  end

  it('should call another endpoint when one is set') do
    allow(http).to(receive(:call).and_return(response))

    client(endpoint: 'http://127.0.0.1:4566/').secret_string(secret_id: 'mobile', credentials:)

    expect(http).to(have_received(:call).with(hash_including(url: 'http://127.0.0.1:4566/')))
  end

  it('should return nil for a binary secret') do
    allow(http).to(receive(:call).and_return(response(body: '{"SecretBinary":"AAEC"}')))

    expect(client.secret_string(secret_id: 'mobile', credentials:)).to(be_nil)
  end

  it("should name AWS's error type and message, and the credentials' origin") do
    allow(http).to(receive(:call).and_return(response(status: 400, body: JSON.generate('__type' => 'ResourceNotFoundException', 'Message' => "Secrets Manager can't find the specified secret."))))

    expect { client.secret_string(secret_id: 'mobile/ios', credentials:) }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable, "AWS Secrets Manager refused mobile/ios with role arn:x (ResourceNotFoundException: Secrets Manager can't find the specified secret.)")
    )
  end

  it('should report a status without a JSON error, and a failed connection') do
    allow(http).to(receive(:call).and_return(response(status: 503, body: '<html>')))
    expect { client.secret_string(secret_id: 'm', credentials:) }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /\(HTTP 503\)/))

    allow(http).to(receive(:call).and_raise(SecureKeys::Infrastructure::Http::Client::Failed, 'secretsmanager.us-east-1.amazonaws.com: SocketError'))
    expect { client.secret_string(secret_id: 'm', credentials:) }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /Calling AWS Secrets Manager failed/))
  end

  it('should not quote a body that is not JSON') do
    allow(http).to(receive(:call).and_return(response(body: 'apiKey=leaked')))

    expect { client.secret_string(secret_id: 'm', credentials:) }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable) { |error| expect(error.message).not_to(include('leaked')) })
  end

  it('should return the version\'s creation date with its value') do
    body = JSON.generate('Name' => 'mobile', 'SecretString' => '{"apiKey":"v"}', 'CreatedDate' => 1_766_534_400.123)
    allow(http).to(receive(:call).and_return(response(body:)))

    value = client.secret_value(secret_id: 'mobile', credentials:)

    expect([value.string, value.created_at]).to(eq(['{"apiKey":"v"}', Time.at(1_766_534_400.123).utc]))
  end

  it('should leave the date out when AWS sends none') do
    allow(http).to(receive(:call).and_return(response))

    expect(client.secret_value(secret_id: 'mobile', credentials:).created_at).to(be_nil)
  end
end
