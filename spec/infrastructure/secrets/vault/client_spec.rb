require 'json'
require 'secure_keys/infrastructure/secrets/vault/client'

describe(SecureKeys::Infrastructure::Secrets::Vault::Client) do
  let(:http) { double('http') }

  def response(status: 200, body: '{"data":{}}')
    SecureKeys::Infrastructure::Http::Client::Response.new(status:, body:, headers: {})
  end

  def client(namespace: nil)
    described_class.new(address: 'https://vault.example.com', namespace:, http:)
  end

  it('should GET under /v1 with the token, and the namespace when set') do
    allow(http).to(receive(:call).and_return(response))

    expect(client(namespace: 'admin').get(path: 'secret/data/mobile', token: 'hvs.token')).to(eq('data' => {}))
    expect(http).to(
      have_received(:call).with(
        url: 'https://vault.example.com/v1/secret/data/mobile',
        headers: { 'X-Vault-Token' => 'hvs.token', 'X-Vault-Request' => 'true', 'X-Vault-Namespace' => 'admin' },
        body: nil
      )
    )
  end

  it('should POST JSON without a token') do
    allow(http).to(receive(:call).and_return(response(body: '{"auth":{}}')))

    client.post(path: 'auth/jwt/login', body: { 'role' => 'ci', 'jwt' => 'x' })

    expect(http).to(
      have_received(:call).with(
        url: 'https://vault.example.com/v1/auth/jwt/login',
        headers: { 'Content-Type' => 'application/json', 'X-Vault-Request' => 'true' },
        body: '{"role":"ci","jwt":"x"}'
      )
    )
  end

  it("should raise Vault's errors with the status") do
    allow(http).to(receive(:call).and_return(response(status: 403, body: '{"errors":["1 error occurred:\n\t* permission denied\n\n"]}')))

    expect { client.get(path: 'secret/data/x', token: 't') }.to(
      raise_error(SecureKeys::Infrastructure::Secrets::Vault::Failure) do |error|
        expect(error.status).to(eq(403))
        expect(error.message).to(eq('HTTP 403: permission denied'))
        expect(error).to(be_a(SecureKeys::Domain::SecretUnavailable))
      end
    )
  end

  it("should keep each of Go's listed errors on one line") do
    allow(http).to(receive(:call).and_return(response(status: 400, body: JSON.generate('errors' => ["2 errors occurred:\n\t* first\n\t* second\n\n", 'plain']))))

    expect { client.get(path: 'p', token: 't') }.to(raise_error(SecureKeys::Infrastructure::Secrets::Vault::Failure, 'HTTP 400: first; second; plain'))
  end

  it('should give the status alone without a JSON error, and never quote a body that is not JSON') do
    allow(http).to(receive(:call).and_return(response(status: 404, body: '{"errors":[]}')))
    expect { client.get(path: 'p', token: 't') }.to(raise_error(SecureKeys::Infrastructure::Secrets::Vault::Failure, 'HTTP 404'))

    allow(http).to(receive(:call).and_return(response(body: 'apiKey=leaked')))
    expect { client.get(path: 'p', token: 't') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, 'Vault answered p with something other than JSON'))
  end

  it('should report a failed connection') do
    allow(http).to(receive(:call).and_raise(SecureKeys::Infrastructure::Http::Client::Failed, 'vault.example.com: ECONNREFUSED'))

    expect { client.get(path: 'p', token: 't') }.to(raise_error(SecureKeys::Domain::SecretUnavailable, 'Calling Vault failed (vault.example.com: ECONNREFUSED)'))
  end
end
