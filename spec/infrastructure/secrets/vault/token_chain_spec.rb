require 'tmpdir'
require 'secure_keys/domain/environments/vault_settings'
require 'secure_keys/infrastructure/secrets/vault/client'
require 'secure_keys/infrastructure/secrets/vault/token_chain'

describe(SecureKeys::Infrastructure::Secrets::Vault::TokenChain) do
  let(:client) { double('client') }
  let(:id_token) { double('id_token', available?: false) }
  let(:home) { Dir.mktmpdir('vault_token_chain_spec') }

  after(:each) do
    FileUtils.rm_rf(home)
  end

  def chain(env: {}, **settings)
    described_class.new(settings: SecureKeys::Domain::Environments::VaultSettings.new(path: 'mobile', **settings), client:, env:, id_token:, home:)
  end

  it("should log in to the JWT role with the job's OIDC token first, once") do
    allow(id_token).to(receive_messages(available?: true, fetch: 'oidc-jwt'))
    allow(client).to(receive(:post).and_return('auth' => { 'client_token' => 'hvs.ci' }))
    tokens = chain(role: 'secure-keys-ci', auth_mount: 'github', env: { 'VAULT_TOKEN' => 'hvs.env' })

    2.times { expect(tokens.fetch).to(eq('hvs.ci')) }
    expect(tokens.origin).to(eq('JWT role secure-keys-ci'))
    expect(client).to(have_received(:post).once.with(path: 'auth/github/login', body: { 'role' => 'secure-keys-ci', 'jwt' => 'oidc-jwt' }))
  end

  it("should name the role and Vault's reason when the login is refused") do
    allow(id_token).to(receive_messages(available?: true, fetch: 'oidc-jwt'))
    allow(client).to(receive(:post).and_raise(SecureKeys::Infrastructure::Secrets::Vault::Failure.new(status: 400, message: 'error validating claims: claim "sub" does not match')))

    expect { chain(role: 'secure-keys-ci').fetch }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable, 'Vault refused the JWT login for role secure-keys-ci at auth/jwt (HTTP 400: error validating claims: claim "sub" does not match)')
    )
  end

  it('should refuse a login answer without a token') do
    allow(id_token).to(receive_messages(available?: true, fetch: 'oidc-jwt'))
    allow(client).to(receive(:post).and_return('auth' => nil))

    expect { chain(role: 'ci').fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /returned no token/))
  end

  it('should use VAULT_TOKEN, then ~/.vault-token') do
    expect(chain(env: { 'VAULT_TOKEN' => 'hvs.env' }).tap(&:fetch).then { |tokens| [tokens.fetch, tokens.origin] }).to(eq(%w[hvs.env VAULT_TOKEN]))

    File.write(File.join(home, '.vault-token'), "hvs.file\n")
    expect(chain.tap(&:fetch).then { |tokens| [tokens.fetch, tokens.origin] }).to(eq(['hvs.file', '~/.vault-token']))
  end

  it('should say what is missing') do
    expect { chain(role: 'secure-keys-ci').fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /no OIDC token for role secure-keys-ci \(GitHub Actions needs permissions: id-token: write/))
    expect { chain.fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, 'No Vault token: no vault: role: for OIDC, no VAULT_TOKEN, and no ~/.vault-token (run vault login)'))
  end
end
