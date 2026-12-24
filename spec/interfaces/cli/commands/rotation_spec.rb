require 'json'
require 'open3'
require 'tmpdir'
require 'uri'
require_relative '../../../helpers/fake_http_server'

# Key rotation end to end: bin/secure-keys against a fake AWS Secrets Manager whose secret version
# is as old as each example needs. The build warns or fails, doctor reports each age, and the
# inventory records what the build embedded.
describe('secure-keys with a maximum age') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_rotation_spec') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:inventory) { File.join(dir, '.secure-keys/inventory.json') }
  let(:age_days) { 120 }
  let(:server) do
    created = Time.now.to_f - (age_days * 86_400)
    FakeHttpServer.new do |_request|
      [200, JSON.generate('Name' => 'mobile/ios', 'SecretString' => JSON.generate('apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456'), 'CreatedDate' => created)]
    end
  end
  let(:env) do
    {
      'CI' => 'false', 'GITHUB_ACTIONS' => nil, 'SECURE_KEYS_CI' => nil, 'SRCROOT' => nil, 'SECURE_KEYS_POLICY' => nil,
      'ACTIONS_ID_TOKEN_REQUEST_URL' => nil, 'ACTIONS_ID_TOKEN_REQUEST_TOKEN' => nil, 'AWS_ROLE_ARN' => nil, 'AWS_PROFILE' => nil,
      'AWS_ACCESS_KEY_ID' => 'AKIAFAKE', 'AWS_SECRET_ACCESS_KEY' => 'fake-secret', 'AWS_SESSION_TOKEN' => nil,
      'AWS_ENDPOINT_URL' => nil, 'AWS_ENDPOINT_URL_SECRETS_MANAGER' => server.url('/sm/'),
    }
  end

  after(:each) do
    server.stop
    FileUtils.rm_rf(dir)
  end

  def write_config(rotation: "    rotation:\n      max_age: 90d\n")
    File.write(File.join(dir, '.secure-keys.yml'), <<~YAML + rotation)
      environments:
        production:
          source: aws
          aws:
            secret: mobile/ios
            region: us-east-1
          keys: [apiKey, mapsKey]
    YAML
  end

  def write_policy(content)
    File.write(File.join(dir, '.secure-keys-policy.yml'), "version: 1\n#{content}")
  end

  def run(*args, env: self.env)
    stdout, stderr, status = Open3.capture3(env, bin, *args, chdir: dir)
    [stdout, stderr, status.exitstatus]
  end

  it('should warn about an overdue secret in the build, still build, and record the inventory') do
    write_config

    _, stderr, code = run('source', '--env', 'production')

    expect(code).to(eq(0), stderr)
    expect(stderr).to(include('apiKey is 120 days old, past its limit of 90 days', 'mapsKey is 120 days old'))
    expect(File.exist?(output)).to(be(true))
    secrets = JSON.parse(File.read(inventory)).fetch('secrets')
    expect(secrets.map { |secret| [secret['name'], secret['age_seconds'] / 86_400, secret['max_age_seconds'] / 86_400, secret['status']] }).to(eq([['apiKey', 120, 90, 'overdue'], ['mapsKey', 120, 90, 'overdue']]))
    expect(File.read(inventory) + stderr).not_to(include('api-value-123', 'maps-value-456'))
  end

  it('should print the warnings as Xcode build warnings in a build phase') do
    write_config

    _, stderr, = run('source', '--env', 'production', env: env.merge('SRCROOT' => dir))

    expect(stderr).to(include("warning: apiKey is 120 days old, past its limit of 90 days: rotate it (secure-keys doctor shows how)\n"))
  end

  it('should fail the build before writing anything when the policy enforces ages there') do
    write_config
    write_policy("rotation:\n  enforce: build\n")

    _, stderr, code = run('source', '--env', 'production')

    expect(code).to(eq(1))
    expect(stderr).to(include('The organization policy (.secure-keys-policy.yml) forbids this: secrets are past their rotation date: apiKey (120 days old, max 90 days), mapsKey (120 days old, max 90 days)'))
    expect(File.exist?(output)).to(be(false))
  end

  it('should apply the organization cap to a project without rotation:') do
    write_config(rotation: '')
    write_policy("rotation:\n  max_age: 180d\n")

    _, stderr, code = run('source', '--env', 'production')

    expect(code).to(eq(0), stderr)
    expect(stderr).not_to(include('days old'))
    expect(JSON.parse(File.read(inventory))['secrets'].first).to(include('max_age_seconds' => 180 * 86_400, 'status' => 'ok'))
  end

  describe('doctor') do
    it('should fail overdue secrets in a Rotation group, with how to rotate them') do
      write_config

      stdout, _, code = run('doctor', '--env', 'production')

      expect(code).to(eq(1))
      expect(stdout).to(include('Rotation', '✗ apiKey', 'overdue by 30 days: changed 120 days ago', 'max 90'))
      expect(stdout).to(include('→ Get a new value from its provider, then secure-keys keys rotate apiKey --env production'))
    end

    context('with recent secrets') do
      let(:age_days) { 10 }

      it('should pass them and report their ages in JSON') do
        write_config

        stdout, = run('doctor', '--env', 'production', '--format', 'json')
        rotation = JSON.parse(stdout).fetch('rotation')

        expect(rotation.map { |secret| [secret['name'], secret['status'], secret['age_seconds'] / 86_400, secret['max_age_seconds'] / 86_400] }).to(eq([['apiKey', 'ok', 10, 90], ['mapsKey', 'ok', 10, 90]]))
        expect(rotation.first['changed_at']).to(match(/\A\d{4}-\d\d-\d\dT/))
      end
    end

    it('should report a project limit above the organization cap in the policy group') do
      write_config(rotation: "    rotation:\n      keys:\n        mapsKey: 365d\n")
      write_policy("rotation:\n  max_age: 180d\n")

      stdout, = run('doctor', '--env', 'production')

      expect(stdout).to(include("✗ rotation  rotation max_age is above the organization's 180d: mapsKey (365d)", 'Lower max_age under rotation: in .secure-keys.yml to 180d or less for mapsKey'))
    end
  end

  it('should declare the inventory in the build phase only when a secret has a maximum age') do
    write_config
    stdout, = run('source', 'phase', '--format', 'json')
    expect(JSON.parse(stdout)['output_paths']).to(include('.secure-keys/inventory.json'))

    write_config(rotation: '')
    stdout, = run('source', 'phase', '--format', 'json')
    expect(JSON.parse(stdout)['output_paths']).not_to(include('.secure-keys/inventory.json'))

    write_policy("rotation:\n  max_age: 1y\n")
    stdout, = run('source', 'phase', '--format', 'json')
    expect(JSON.parse(stdout)['output_paths']).to(include('.secure-keys/inventory.json'))
  end

  it('should show where to rotate a secret kept in AWS, keeping the value out of shell history') do
    write_config

    stdout, _, code = run('keys', 'rotate', 'apiKey', '--env', 'production')

    expect(code).to(eq(0))
    expect(stdout).to(include("secure-keys reads 'apiKey' from the AWS secret mobile/ios", 'aws secretsmanager put-secret-value --secret-id mobile/ios --secret-string file://secret.json'))
    expect(server.received).to(be_empty)
  end
end
