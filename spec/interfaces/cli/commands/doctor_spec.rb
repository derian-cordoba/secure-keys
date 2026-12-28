require 'English'
require 'json'
require 'open3'
require 'tmpdir'

describe('secure-keys doctor') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_doctor_cli_spec') }
  # The bin folder on PATH, so the toolchain check finds secure-keys in CI mode
  let(:ci_env) do
    {
      'SECURE_KEYS_CI' => 'true',
      'PATH' => "#{File.dirname(bin)}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH', '')}",
      'SECURE_KEYS_IDENTIFIER' => 'apiKey,mapsKey',
      'APIKEY' => 'api-value-123',
      'MAPSKEY' => 'maps-value-456',
    }
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def run(*args, env: ci_env)
    stdout, stderr, status = Open3.capture3(env, bin, 'doctor', *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  it('should print the doctor help') do
    expected_help = [
      'Usage: secure-keys doctor [--options]',
      '',
      'Check that every secret resolves and that the Xcode integration and toolchain are',
      'set up, without printing any value. Exits 1 when a check fails.',
      '',
      '-h, --help                       Show help for the doctor command',
      '-e, --env NAME                   Environment from .secure-keys.yml (default: $SECURE_KEYS_ENV)',
      '-t, --target NAME                Xcode target to check (default: every target with the secure-keys phase)',
      '--xcodeproj PATH             Xcode project (default: first *.xcodeproj in the current directory)',
      '--allow-production           Report live production credentials as a warning instead of a failure',
      '--ci                         Check environment variables instead of the Keychain (default: auto-detected)',
      '--policy PATH                Organization policy (default: $SECURE_KEYS_POLICY, else .secure-keys-policy.yml)',
      '--format FORMAT              text, json (dashboards and other tools) or sarif (GitHub code scanning) (default: text)',
      '-i, --identifier IDENTIFIER      Key list identifier (default: "secure-keys")',
      '-d, --delimiter DELIMITER        Key list delimiter (default: ",")',
      '--env-file PATH              Load variables from a dotenv file (default: $SECURE_KEYS_ENV_FILE)',
      '--no-env-file                Load no dotenv file, even if SECURE_KEYS_ENV_FILE is set',
      '',
      'Examples:',
      'secure-keys doctor',
      'secure-keys doctor --env development --target MyApp',
      'secure-keys doctor --ci   # in a CI job, before xcodebuild',
      'secure-keys doctor --format json > doctor.json',
      'secure-keys doctor --ci --format sarif > doctor.sarif'
    ]

    %w[-h --help].each do |option|
      expect(`#{bin} doctor #{option}`.split("\n").map(&:strip)).to(eq(expected_help))
    end
  end

  describe('--format json') do
    def run_json(env: ci_env)
      stdout, stderr, status = Open3.capture3(env, bin, 'doctor', '--format', 'json', chdir: dir)
      [stdout, stderr, status.exitstatus]
    end

    it('should print only JSON, with the same result and exit status as the text report') do
      stdout, stderr, code = run_json

      json = JSON.parse(stdout)
      expect([code, stderr]).to(eq([0, '']))
      expect(json['ok']).to(be(true))
      expect(json['context']).to(include('source' => 'environment', 'identifier' => 'apiKey,mapsKey', 'ci' => true))
      expect(json['checks'].select { |check| check['group'] == 'Secrets' }.map { |check| check.values_at('label', 'status') }).to(eq([%w[apiKey pass], %w[mapsKey pass]]))
    end

    it('should exit 1 on a missing secret, with the fix, and never print a value') do
      stdout, _, code = run_json(env: ci_env.except('MAPSKEY'))
      missing = JSON.parse(stdout)['checks'].find { |check| check['label'] == 'mapsKey' }

      expect(code).to(eq(1))
      expect(missing).to(include('status' => 'fail', 'fix' => { 'kind' => 'export_variable', 'details' => { 'variable' => 'MAPSKEY' }, 'text' => 'Export MAPSKEY in the CI job' }))
      expect(missing).to(include('id' => 'secrets.missing', 'subject' => 'mapsKey'))
      expect(stdout).not_to(include('api-value-123'))
    end

    it('should refuse an unknown format') do
      log, code = run('--format', 'xml')

      expect(code).not_to(eq(0))
      expect(log).to(include('xml'))
    end
  end

  describe('--format sarif') do
    it('should print only SARIF, with an alert for each problem, the exit status of the text report, and never a value') do
      stdout, stderr, status = Open3.capture3(ci_env.except('MAPSKEY'), bin, 'doctor', '--format', 'sarif', chdir: dir)
      run = JSON.parse(stdout)['runs'].first

      expect([status.exitstatus, stderr]).to(eq([1, '']))
      expect(run['results'].map { |result| result.values_at('ruleId', 'level') }).to(eq([%w[secure-keys/doctor/secrets.missing error]]))
      expect(run['results'].first['message']['text']).to(start_with('mapsKey: '))
      expect(run['automationDetails']).to(eq('id' => 'secure-keys/doctor/default/'))
      expect(stdout).not_to(include('api-value-123'))
    end

    it('should be an empty log when every check passes') do
      stdout, _, status = Open3.capture3(ci_env, bin, 'doctor', '--format', 'sarif', chdir: dir)

      expect(status.exitstatus).to(eq(0))
      expect(JSON.parse(stdout)['runs'].first['results']).to(eq([]))
    end
  end

  it('should exit 1 on an unexpected argument') do
    `#{bin} doctor extra 2>&1`

    expect($CHILD_STATUS.exitstatus).to(eq(1))
  end

  it('should exit 0 when every secret resolves, skipping the project checks outside a project') do
    log, code = run

    expect(code).to(eq(0), log)
    expect(log).to(include('✓ apiKey   environment variable APIKEY', 'No .xcodeproj in this folder', 'All checks passed'))
  end

  it('should check the SECURE_KEYS_COMMAND the build phase would run, outside a project') do
    wrapper = File.join(dir, 'tools', 'sk-wrapper')
    FileUtils.mkdir_p(File.dirname(wrapper))
    File.write(wrapper, "#!/bin/sh\nexec #{bin} \"$@\"\n")
    FileUtils.chmod(0o755, wrapper)

    log, = run(env: ci_env.merge('SECURE_KEYS_COMMAND' => wrapper))

    expect(log).to(include("#{wrapper} is on the build phase's PATH"))
  end

  it('should check a project in the Xcode 27 format') do
    FileUtils.cp_r(File.expand_path('../../../fixtures/xcode27/Sample.xcodeproj', __dir__), dir)

    log, code = run

    expect(code).to(eq(1), log)
    expect(log).to(include('Sample.xcodeproj', 'No target has the secure-keys build phase'))
    expect(log).not_to(include('project.xcproj', 'from /'))
  end

  it('should exit 1 and point at the variable to export when a secret is missing, without printing values') do
    log, code = run(env: ci_env.merge('MAPSKEY' => ''))

    expect(code).to(eq(1))
    expect(log).to(include('✗ mapsKey', 'Export MAPSKEY in the CI job', '1 problem'))
    expect(log).not_to(include('api-value-123'))
  end

  it('should exit 1 for an unknown environment') do
    File.write(File.join(dir, '.secure-keys.yml'), "environments:\n  development:\n    source: keychain\n")

    log, code = run('--env', 'qa')

    expect(code).to(eq(1))
    expect(log).to(include('Available environments: development'))
  end
end
