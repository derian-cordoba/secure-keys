require 'json'
require 'tmpdir'
require 'secure_keys/infrastructure/secrets/aws/web_identity_token'

describe(SecureKeys::Infrastructure::Secrets::Aws::WebIdentityToken) do
  let(:http) { double('http') }
  let(:github) { { 'ACTIONS_ID_TOKEN_REQUEST_URL' => 'https://token.actions.example/id?api-version=2.0', 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' => 'request-token' } }

  def token_for(env)
    described_class.new(env:, github: SecureKeys::Infrastructure::Secrets::Oidc::GithubActionsToken.new(env:, http:))
  end

  def response(status: 200, body: JSON.generate('value' => 'github-oidc-token'))
    SecureKeys::Infrastructure::Http::Client::Response.new(status:, body:, headers: {})
  end

  it('should have none outside a CI that provides one') do
    token = token_for({})

    expect(token.available?).to(be(false))
    expect(token.fetch).to(be_nil)
  end

  it('should use SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN first, as GitLab id_tokens set it') do
    token = token_for(github.merge('SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN' => 'gitlab-token'))

    expect(token.fetch).to(eq('gitlab-token'))
    expect(token.origin).to(eq('SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN'))
  end

  it('should read AWS_WEB_IDENTITY_TOKEN_FILE') do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'token')
      File.write(path, "file-token\n")

      expect(token_for({ 'AWS_WEB_IDENTITY_TOKEN_FILE' => path }).fetch).to(eq('file-token'))
      expect { token_for({ 'AWS_WEB_IDENTITY_TOKEN_FILE' => File.join(dir, 'missing') }).fetch }
        .to(raise_error(SecureKeys::Domain::SecretUnavailable, /AWS_WEB_IDENTITY_TOKEN_FILE can't be read/))
    end
  end

  it('should ask GitHub Actions for a token with the STS audience') do
    allow(http).to(receive(:call).and_return(response))

    token = token_for(github)

    expect(token.available?).to(be(true))
    expect(token.fetch).to(eq('github-oidc-token'))
    expect(http).to(
      have_received(:call).with(
        url: 'https://token.actions.example/id?api-version=2.0&audience=sts.amazonaws.com',
        headers: { 'Authorization' => 'bearer request-token', 'Accept' => 'application/json' }
      )
    )
  end

  it("should report GitHub's refusal without its answer") do
    allow(http).to(receive(:call).and_return(response(status: 403, body: 'denied')))

    expect { token_for(github).fetch }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, 'GitHub Actions refused an OIDC token (HTTP 403)'))
  end

  it('should report a failed connection or an empty token') do
    allow(http).to(receive(:call).and_raise(SecureKeys::Infrastructure::Http::Client::Failed, 'token.actions.example: ECONNREFUSED'))
    expect { token_for(github).fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /failed \(token.actions.example: ECONNREFUSED\)/))

    allow(http).to(receive(:call).and_return(response(body: '{"value":""}')))
    expect { token_for(github).fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /empty OIDC token/))
  end
end
