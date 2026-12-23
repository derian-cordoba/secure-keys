require 'json'
require 'open3'
require 'tmpdir'
require 'uri'
require_relative '../../../helpers/fake_http_server'

# `source: aws` end to end: bin/secure-keys against a fake STS and Secrets Manager on 127.0.0.1,
# reached through AWS_ENDPOINT_URL_STS and AWS_ENDPOINT_URL_SECRETS_MANAGER
describe('secure-keys with an aws source') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_aws_backend_spec') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:role) { 'arn:aws:iam::123456789012:role/secure-keys-ci' }
  let(:values) { { 'apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456' } }
  let(:server) do
    FakeHttpServer.new do |request|
      if request.path.start_with?('/sts')
        form = URI.decode_www_form(request.body).to_h
        next [403, '<ErrorResponse><Error><Code>InvalidIdentityToken</Code><Message>Bad token</Message></Error></ErrorResponse>'] unless form['WebIdentityToken'] == 'oidc-token'

        [200, '<R><Credentials><AccessKeyId>ASIAFAKE</AccessKeyId><SecretAccessKey>sts-secret</SecretAccessKey><SessionToken>sts-session</SessionToken></Credentials></R>']
      elsif JSON.parse(request.body)['SecretId'] != 'mobile/ios/production'
        [400, JSON.generate('__type' => 'ResourceNotFoundException', 'Message' => "Secrets Manager can't find the specified secret.")]
      else
        [200, JSON.generate('Name' => 'mobile/ios/production', 'SecretString' => JSON.generate(values))]
      end
    end
  end
  let(:env) do
    {
      'CI' => 'false', 'GITHUB_ACTIONS' => nil, 'SECURE_KEYS_CI' => nil,
      'ACTIONS_ID_TOKEN_REQUEST_URL' => nil, 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' => nil,
      'AWS_ACCESS_KEY_ID' => nil, 'AWS_SECRET_ACCESS_KEY' => nil, 'AWS_SESSION_TOKEN' => nil, 'AWS_PROFILE' => nil,
      'AWS_ROLE_ARN' => nil, 'AWS_WEB_IDENTITY_TOKEN_FILE' => nil, 'AWS_ENDPOINT_URL' => nil, 'AWS_REGION' => nil, 'AWS_DEFAULT_REGION' => nil,
      'SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN' => 'oidc-token',
      'AWS_ENDPOINT_URL_STS' => server.url('/sts/'),
      'AWS_ENDPOINT_URL_SECRETS_MANAGER' => server.url('/sm/'),
    }
  end

  before(:each) do
    write_config
  end

  after(:each) do
    server.stop
    FileUtils.rm_rf(dir)
  end

  def write_config(keys: %w[apiKey mapsKey], secret_id: 'mobile/ios/production')
    File.write(File.join(dir, '.secure-keys.yml'), <<~YAML)
      environments:
        production:
          source: aws
          aws:
            secret: #{secret_id}
            region: us-east-1
            role: #{role}
          keys: #{keys.inspect}
    YAML
  end

  def run(*args, env: self.env)
    stdout, stderr, status = Open3.capture3(env, bin, *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  def calls(prefix)
    server.received.select { |request| request.path.start_with?(prefix) }
  end

  it('should assume the role with the OIDC token, then read every secret in one signed call, without logging values') do
    log, code = run('source', '--env', 'production')

    expect(code).to(eq(0), log)
    expect(File.read(output)).to(include('static var `apiKey`: String', 'static var `mapsKey`: String'))
    expect(log + File.read(output)).not_to(include('api-value-123', 'maps-value-456', 'sts-secret'))
    expect(calls('/sts').length).to(eq(1))
    expect(calls('/sm').length).to(eq(1))
    request = calls('/sm').first
    expect(request.headers).to(include('x-amz-target' => 'secretsmanager.GetSecretValue', 'x-amz-security-token' => 'sts-session'))
    expect(request.headers['authorization']).to(start_with('AWS4-HMAC-SHA256 Credential=ASIAFAKE/'))
  end

  it('should use the key variables instead when there is no OIDC token') do
    keys = env.merge('SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN' => nil, 'AWS_ACCESS_KEY_ID' => 'AKIAENV', 'AWS_SECRET_ACCESS_KEY' => 'env-secret')

    log, code = run('source', '--env', 'production', env: keys)

    expect(code).to(eq(0), log)
    expect(calls('/sts')).to(be_empty)
    expect(calls('/sm').first.headers['authorization']).to(include('Credential=AKIAENV/'))
  end

  it("should report STS's refusal, and leave the file alone") do
    log, code = run('source', '--env', 'production', env: env.merge('SECURE_KEYS_AWS_WEB_IDENTITY_TOKEN' => 'stolen'))

    expect(code).to(eq(1))
    expect(log).to(include("AWS STS refused to assume #{role} (InvalidIdentityToken: Bad token)"))
    expect(File.exist?(output)).to(be(false))
  end

  it("should name AWS's error for an unknown secret") do
    write_config(secret_id: 'mobile/ios/prod')

    log, code = run('source', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("AWS Secrets Manager refused mobile/ios/prod with role #{role} (ResourceNotFoundException: Secrets Manager can't find the specified secret.)"))
  end

  it('should check every secret in doctor with one call, with a fix for the missing one') do
    write_config(keys: %w[apiKey mapsKey stripeKey])

    log, code = run('doctor', '--env', 'production')

    expect(code).to(eq(1))
    expect(log).to(include("environment 'production', AWS Secrets Manager mobile/ios/production", '✓ apiKey', '✓ mapsKey', '✗ stripeKey'))
    expect(log).to(include("Check the environment's aws: secret in a terminal with `aws secretsmanager get-secret-value"))
    expect(log).not_to(include('api-value-123'))
    expect(calls('/sm').length).to(eq(1))
  end

  it('should show the secret in env list, and refuse keys for it') do
    list, list_code = run('env', 'list')
    keys, keys_code = Open3.capture3(env, bin, 'keys', 'add', 'apiKey', '--env', 'production', stdin_data: 'v', chdir: dir)
                           .then { |out, err, status| [out + err, status.exitstatus] }

    expect(list_code).to(eq(0), list)
    expect(list).to(include('Source     : aws', 'AWS secret : mobile/ios/production'))
    expect(keys_code).to(eq(1))
    expect(keys).to(include("Environment 'production' reads secrets from AWS Secrets Manager; `secure-keys keys` manages the Keychain only"))
  end
end
