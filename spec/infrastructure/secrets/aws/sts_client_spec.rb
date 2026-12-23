require 'uri'
require 'secure_keys/infrastructure/secrets/aws/sts_client'

describe(SecureKeys::Infrastructure::Secrets::Aws::StsClient) do
  let(:http) { double('http') }
  let(:role) { 'arn:aws:iam::123456789012:role/secure-keys-ci' }
  let(:success) do
    <<~XML
      <AssumeRoleWithWebIdentityResponse xmlns="https://sts.amazonaws.com/doc/2011-06-15/">
        <AssumeRoleWithWebIdentityResult>
          <Credentials>
            <AccessKeyId>ASIAEXAMPLE</AccessKeyId>
            <SecretAccessKey>sts-secret</SecretAccessKey>
            <SessionToken>sts-session</SessionToken>
            <Expiration>2026-12-23T20:00:00Z</Expiration>
          </Credentials>
        </AssumeRoleWithWebIdentityResult>
      </AssumeRoleWithWebIdentityResponse>
    XML
  end

  def response(status: 200, body: success)
    SecureKeys::Infrastructure::Http::Client::Response.new(status:, body:, headers: {})
  end

  it('should trade the token for credentials at the regional endpoint') do
    allow(http).to(receive(:call).and_return(response))

    credentials = described_class.new(http:).assume_role(role:, token: 'oidc-token', region: 'eu-west-1')

    expect([credentials.access_key_id, credentials.secret_access_key, credentials.session_token]).to(eq(%w[ASIAEXAMPLE sts-secret sts-session]))
    expect(credentials.origin).to(eq("role #{role}"))
    expect(http).to(have_received(:call)) do |url:, headers:, body:|
      expect(url).to(eq('https://sts.eu-west-1.amazonaws.com/'))
      expect(headers).to(eq('Content-Type' => 'application/x-www-form-urlencoded'))
      expect(URI.decode_www_form(body).to_h).to(
        eq('Action' => 'AssumeRoleWithWebIdentity', 'Version' => '2011-06-15', 'RoleArn' => role, 'RoleSessionName' => 'secure-keys', 'WebIdentityToken' => 'oidc-token')
      )
    end
  end

  it('should call another endpoint when one is set') do
    allow(http).to(receive(:call).and_return(response))

    described_class.new(endpoint: 'http://localhost:4566/', http:).assume_role(role:, token: 't', region: 'us-east-1')

    expect(http).to(have_received(:call).with(hash_including(url: 'http://localhost:4566/')))
  end

  it("should name STS's error code and message") do
    error = '<ErrorResponse><Error><Type>Sender</Type><Code>AccessDenied</Code><Message>Not authorized to perform sts:AssumeRoleWithWebIdentity</Message></Error></ErrorResponse>'
    allow(http).to(receive(:call).and_return(response(status: 403, body: error)))

    expect { described_class.new(http:).assume_role(role:, token: 't', region: 'us-east-1') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, "AWS STS refused to assume #{role} (AccessDenied: Not authorized to perform sts:AssumeRoleWithWebIdentity)"))
  end

  it('should refuse an answer without credentials, and report a failed connection') do
    allow(http).to(receive(:call).and_return(response(body: '<ok/>')))
    expect { described_class.new(http:).assume_role(role:, token: 't', region: 'us-east-1') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /without credentials/))

    allow(http).to(receive(:call).and_raise(SecureKeys::Infrastructure::Http::Client::Failed, 'sts.us-east-1.amazonaws.com: SocketError'))
    expect { described_class.new(http:).assume_role(role:, token: 't', region: 'us-east-1') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /Calling AWS STS failed/))
  end
end
