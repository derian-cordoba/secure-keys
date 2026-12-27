require 'json'
require 'openssl'
require 'open3'
require 'tmpdir'
require_relative '../../../helpers/fake_http_server'

# A repository's policy that extends a central one on a server: `policy pull`, then builds,
# `source phase`, `doctor` and `policy show` that read only the pulled copy
describe('secure-keys with a central organization policy') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_central_policy_spec') }
  let(:central) { "version: 1\nsecrets:\n  forbidden: ['maps*']\nexceptions_policy:\n  max_days: 90\n" }
  let(:server) { FakeHttpServer.new { |request| request.headers['authorization'] == 'Bearer org-token' ? [200, central] : [401, 'no'] } }
  let(:env) do
    {
      'SECURE_KEYS_CI' => 'true', 'CI' => 'true', 'SECURE_KEYS_POLICY' => nil, 'SRCROOT' => nil, 'ORG_POLICY_TOKEN' => 'org-token',
      'SECURE_KEYS_IDENTIFIER' => 'apiKey,mapsKey', 'apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456',
    }
  end

  after(:each) do
    server.stop
    FileUtils.rm_rf(dir)
  end

  def write_policy(extra = '', pin: nil)
    File.write(File.join(dir, '.secure-keys-policy.yml'), <<~YAML + extra)
      version: 1
      extends:
        url: #{server.url('/secure-keys/base.yml')}
        token_env: ORG_POLICY_TOKEN
      #{"  sha256: #{pin}" if pin}
    YAML
  end

  def run(*args, env: self.env)
    stdout, stderr, status = Open3.capture3(env, bin, *args, chdir: dir)
    [stdout + stderr, status.exitstatus, stdout]
  end

  it('should refuse to build before the central policy is pulled, then build from the copy without the network') do
    write_policy

    log, code = run('source')
    expect(code).to(eq(1))
    expect(log).to(include("extends #{server.url('/secure-keys/base.yml')}, which hasn't been fetched: run 'secure-keys policy pull'"))

    log, code = run('policy', 'pull')
    expect(code).to(eq(0), log)
    expect(log).to(match(%r{Pulled the organization policy from http://127.0.0.1:\d+/secure-keys/base.yml into .secure-keys/policy/base.yml \(sha256 [0-9a-f]{64}\)}))
    expect(log).not_to(include('org-token'))

    server.stop
    allow(server).to(receive(:stop))
    log, code = run('source')
    expect(code).to(eq(1))
    expect(log).to(include('The organization policy (.secure-keys-policy.yml (extends http://127.0.0.1', 'forbidden secret names: mapsKey (maps*)'))
    expect(log).not_to(include('maps-value-456'))
  end

  it('should let the repository list an exception under the central exceptions_policy') do
    expires = Time.now.utc.to_date + 30
    write_policy(<<~YAML)
      exceptions:
        - rule: secrets.forbidden
          names: [mapsKey]
          reason: Proxying map tiles
          ticket: SEC-7
          owner: mobile
          expires: #{expires.iso8601}
    YAML
    run('policy', 'pull')

    log, code = run('source', env: env.merge('SRCROOT' => dir))
    expect(code).to(eq(0), log)
    expect(log).to(include("warning: policy exception SEC-7 waives secrets.forbidden (mapsKey) until #{expires.iso8601}"))

    _, code, stdout = run('policy', 'show', '--format', 'json')
    document = JSON.parse(stdout)
    expect(code).to(eq(0))
    expect(document).to(include('schema_version' => 1, 'rules' => { 'secrets.forbidden' => ['maps*'] }, 'exceptions_policy' => { 'local' => 'allowed', 'max_days' => 90, 'not_waivable' => [] }))
    expect(document['base']).to(include('pinned' => false, 'sha256' => OpenSSL::Digest.hexdigest('SHA256', central)))
    expect(document['exceptions'].first).to(include('ticket' => 'SEC-7', 'state' => 'active', 'expires' => expires.iso8601))

    log, = run('policy', 'show')
    expect(log).to(include('Central policy: http://127.0.0.1', 'secrets.forbidden  maps*', "SEC-7  secrets.forbidden (mapsKey), mobile, until #{expires.iso8601} [active]"))
  end

  it('should keep nothing when the download does not match the pin') do
    write_policy(pin: 'f' * 64)

    log, code = run('policy', 'pull')

    expect(code).to(eq(1))
    expect(log).to(include("doesn't match extends.sha256", 'nothing was saved'))
    expect(File.exist?(File.join(dir, '.secure-keys/policy/base.yml'))).to(be(false))
  end

  it('should say why a pull is refused by the server, without the token') do
    write_policy
    log, code = run('policy', 'pull', env: env.merge('ORG_POLICY_TOKEN' => 'wrong-token'))

    expect(code).to(eq(1))
    expect(log).to(include('answered HTTP 401 (is the token in extends.token_env allowed to read it?)'))
    expect(log).not_to(include('wrong-token'))
  end

  it('should list the pulled copy as an input of the build phase') do
    write_policy
    run('policy', 'pull')

    _, code, stdout = run('source', 'phase', '--format', 'json')

    expect(code).to(eq(0))
    expect(JSON.parse(stdout)['input_paths']).to(eq(%w[.secure-keys-policy.yml .secure-keys/policy/base.yml .secure-keys/policy/lock.json]))
  end

  it('should report the copy in doctor, and fail doctor when it was edited by hand') do
    write_policy
    run('policy', 'pull')

    log, = run('doctor')
    expect(log).to(match(%r{Central policy http://127.0.0.1:\d+/secure-keys/base.yml.*pulled today}))

    File.write(File.join(dir, '.secure-keys/policy/base.yml'), "version: 1\n")
    log, code = run('doctor')
    expect(code).to(eq(1))
    expect(log).to(include('.secure-keys/policy/base.yml changed after it was fetched'))
  end

  it('should explain what pull does without a central policy') do
    log, code = run('policy', 'pull')
    expect([code, log]).to(match([1, /There is no organization policy here/]))

    File.write(File.join(dir, '.secure-keys-policy.yml'), "version: 1\n")
    log, code = run('policy', 'pull')
    expect([code, log]).to(match([1, /doesn't extend a central policy \(extends:\)/]))

    File.write(File.join(dir, '.secure-keys-policy.yml'), "version: 1\nextends:\n  path: base.yml\n")
    log, code = run('policy', 'pull')
    expect([code, log]).to(match([0, /extends base.yml, which is read from there: there is nothing to pull/]))
  end
end
