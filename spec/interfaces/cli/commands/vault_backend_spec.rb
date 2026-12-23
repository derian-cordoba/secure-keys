require 'json'
require 'open3'
require 'tmpdir'
require_relative '../../../helpers/fake_http_server'

# `source: vault` end to end: bin/secure-keys against a fake Vault on 127.0.0.1, with a JWT login
describe('secure-keys with a vault source') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_vault_backend_spec') }
  let(:home) { Dir.mktmpdir('secure_keys_vault_backend_home') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:values) { { 'apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456' } }
  let(:server) do
    FakeHttpServer.new do |request|
      case request.path
      when '/v1/auth/jwt/login'
        body = JSON.parse(request.body)
        next [400, '{"errors":["error validating token: invalid audience (aud) claim"]}'] unless body == { 'role' => 'secure-keys-ci', 'jwt' => 'oidc-jwt' }

        [200, JSON.generate('auth' => { 'client_token' => 'hvs.from-jwt' })]
      when '/v1/secret/data/mobile/ios/production'
        next [403, '{"errors":["permission denied"]}'] unless %w[hvs.from-jwt hvs.env].include?(request.headers['x-vault-token'])

        [200, JSON.generate('data' => { 'data' => values, 'metadata' => { 'version' => 3 } })]
      else
        [404, '{"errors":[]}']
      end
    end
  end
  let(:env) do
    {
      'CI' => 'false', 'GITHUB_ACTIONS' => nil, 'SECURE_KEYS_CI' => nil, 'HOME' => home,
      'ACTIONS_ID_TOKEN_REQUEST_URL' => nil, 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' => nil,
      'VAULT_TOKEN' => nil, 'VAULT_NAMESPACE' => nil, 'VAULT_CACERT' => nil,
      'VAULT_ADDR' => server.url.delete_suffix('/'),
      'SECURE_KEYS_VAULT_ID_TOKEN' => 'oidc-jwt',
    }
  end

  before(:each) do
    write_config
  end

  after(:each) do
    server.stop
    FileUtils.rm_rf([dir, home])
  end

  def write_config(keys: %w[apiKey mapsKey], path: 'mobile/ios/production')
    File.write(File.join(dir, '.secure-keys.yml'), <<~YAML)
      environments:
        production:
          source: vault
          vault:
            path: #{path}
            role: secure-keys-ci
          keys: #{keys.inspect}
    YAML
  end

  def run(*args, env: self.env)
    stdout, stderr, status = Open3.capture3(env, bin, *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  def calls(path)
    server.received.select { |request| request.path == path }
  end

  it('should log in with the OIDC token, then read every secret in one call, without logging values') do
    log, code = run('source', '--env', 'production')

    expect(code).to(eq(0), log)
    expect(File.read(output)).to(include('static var `apiKey`: String', 'static var `mapsKey`: String'))
    expect(log + File.read(output)).not_to(include('api-value-123', 'maps-value-456', 'hvs.from-jwt'))
    expect(calls('/v1/auth/jwt/login').length).to(eq(1))
    expect(calls('/v1/secret/data/mobile/ios/production').map { |request| request.headers['x-vault-token'] }).to(eq(['hvs.from-jwt']))
  end

  it('should use VAULT_TOKEN without an OIDC token') do
    log, code = run('source', '--env', 'production', env: env.merge('SECURE_KEYS_VAULT_ID_TOKEN' => nil, 'VAULT_TOKEN' => 'hvs.env'))

    expect(code).to(eq(0), log)
    expect(calls('/v1/auth/jwt/login')).to(be_empty)
  end

  it("should report Vault's refusal of the login, and leave the file alone") do
    log, code = run('source', '--env', 'production', env: env.merge('SECURE_KEYS_VAULT_ID_TOKEN' => 'other-jwt'))

    expect(code).to(eq(1))
    expect(log).to(include('Vault refused the JWT login for role secure-keys-ci at auth/jwt (HTTP 400: error validating token: invalid audience (aud) claim)'))
    expect(File.exist?(output)).to(be(false))
  end

  it('should name the path for a secret that is not there') do
    write_config(path: 'mobile/ios/prod')

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include('Vault refused secret/mobile/ios/prod with JWT role secure-keys-ci (HTTP 404)'))
  end

  it('should check every secret in doctor with one read, with a fix for the missing one') do
    write_config(keys: %w[apiKey mapsKey stripeKey])

    log, code = run('doctor', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("environment 'production', Vault secret/mobile/ios/production", '✓ apiKey', '✓ mapsKey', '✗ stripeKey'))
    expect(log).to(include("Check the environment's vault: secret in a terminal with `vault kv get"))
    expect(log).not_to(include('api-value-123'))
    expect(calls('/v1/secret/data/mobile/ios/production').length).to(eq(1))
  end

  it('should show the secret in env list, and refuse keys for it') do
    list, list_code = run('env', 'list')
    keys, keys_code = Open3.capture3(env, bin, 'keys', 'add', 'apiKey', '--env', 'production', stdin_data: 'v', chdir: dir)
                           .then { |out, err, status| [out + err, status.exitstatus] }

    expect(list_code).to(eq(0), list)
    expect(list).to(include('Source     : vault', 'Vault      : secret/mobile/ios/production'))
    expect(keys_code).to(eq(1))
    expect(keys).to(include("Environment 'production' reads secrets from Vault; `secure-keys keys` manages the Keychain only"))
  end
end
