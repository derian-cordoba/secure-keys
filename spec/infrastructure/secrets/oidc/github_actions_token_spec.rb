require 'json'
require 'secure_keys/infrastructure/secrets/oidc/github_actions_token'

describe(SecureKeys::Infrastructure::Secrets::Oidc::GithubActionsToken) do
  let(:http) { double('http') }
  let(:env) { { 'ACTIONS_ID_TOKEN_REQUEST_URL' => 'https://token.actions.example/id?api-version=2.0', 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' => 'request-token' } }

  def response(status: 200, body: JSON.generate('value' => 'github-oidc-token'))
    SecureKeys::Infrastructure::Http::Client::Response.new(status:, body:, headers: {})
  end

  it('should be available only with both variables GitHub sets') do
    expect(described_class.new(env:, http:).available?).to(be(true))
    expect(described_class.new(env: env.merge('ACTIONS_ID_TOKEN_REQUEST_TOKEN' => ''), http:).available?).to(be(false))
  end

  it('should ask for a token with the given audience') do
    allow(http).to(receive(:call).and_return(response))

    expect(described_class.new(env:, http:).fetch(audience: 'vault')).to(eq('github-oidc-token'))
    expect(http).to(
      have_received(:call).with(
        url: 'https://token.actions.example/id?api-version=2.0&audience=vault',
        headers: { 'Authorization' => 'bearer request-token', 'Accept' => 'application/json' }
      )
    )
  end

  it('should not quote an answer that is not a token') do
    allow(http).to(receive(:call).and_return(response(body: 'not-json-leak')))

    expect { described_class.new(env:, http:).fetch(audience: 'vault') }
      .to(raise_error(SecureKeys::Domain::SecretUnavailable, 'GitHub Actions returned something other than an OIDC token'))
  end
end
