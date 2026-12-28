require 'open3'
require 'tmpdir'
require 'xcodeproj'

# The organization policy end to end: the build, `source install`, `source phase` and `doctor`
describe('secure-keys with an organization policy') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_policy_spec') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:project_path) { File.join(dir, 'App.xcodeproj') }
  # The bin folder on PATH, so doctor's toolchain check finds secure-keys in CI mode on any machine
  let(:env) do
    {
      'PATH' => "#{File.dirname(bin)}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH', '')}",
      'SECURE_KEYS_CI' => 'true', 'CI' => 'true', 'SECURE_KEYS_POLICY' => nil, 'SRCROOT' => nil,
      'SECURE_KEYS_IDENTIFIER' => 'apiKey,mapsKey', 'apiKey' => 'api-value-123', 'mapsKey' => 'maps-value-456',
    }
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def write_policy(content, name: '.secure-keys-policy.yml')
    File.write(File.join(dir, name), "version: 1\n#{content}")
  end

  def run(*args, env: self.env)
    stdout, stderr, status = Open3.capture3(env, bin, *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  def create_project(sandboxed: false)
    project = Xcodeproj::Project.new(project_path)
    target = project.new_target(:application, 'App', :ios, '16.0')
    target.build_configurations.each { |configuration| configuration.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'YES' } if sandboxed
    project.save
  end

  # MARK: build

  it('should fail the build when CI reads plain variables and the policy wants a secret manager') do
    write_policy("sources:\n  ci: [aws, vault]\n")

    log, code = run('source')

    expect(code).to(eq(1))
    expect(log).to(include("The organization policy (.secure-keys-policy.yml) forbids this: CI builds must read secrets from aws or vault, not 'environment'"))
    expect(File.exist?(output)).to(be(false))
  end

  describe('sources.ci, for an environment that reads from a command') do
    before(:each) do
      write_policy("sources:\n  ci: [aws, vault]\n")
      File.write(File.join(dir, '.secure-keys.yml'), "environments:\n  team:\n    source: command\n    command: /bin/echo {name}\n    keys: [apiKey]\n")
    end

    it('should fail the build on CI, whatever the source') do
      log, code = run('source', '--env', 'team')

      expect(code).to(eq(1))
      expect(log).to(include("CI builds must read secrets from aws or vault, not 'command'"))
    end

    it('should fail doctor on CI too') do
      log, code = run('doctor', '--env', 'team')

      expect(code).to(eq(1))
      expect(log).to(include("CI builds must read secrets from aws or vault, not 'command'"))
    end

    it('should not apply off CI') do
      log, code = run('source', '--env', 'team', env: env.merge('SECURE_KEYS_CI' => nil, 'CI' => nil, 'GITHUB_ACTIONS' => nil, 'GITHUB_ACTION' => nil))

      expect(code).to(eq(0), log)
    end
  end

  it('should fail the build on a forbidden name, even with --allow-production') do
    write_policy("secrets:\n  forbidden: ['maps*']\n")

    log, code = run('source', '--allow-production')

    expect(code).to(eq(1))
    expect(log).to(include('forbidden secret names: mapsKey (maps*)'))
    expect(log).not_to(include('api-value-123', 'maps-value-456'))
  end

  describe('with an exception') do
    def write_exception(expires)
      write_policy(<<~YAML)
        secrets:
          forbidden: ['maps*']
        exceptions:
          - rule: secrets.forbidden
            names: [mapsKey]
            reason: Moving the map tiles behind our proxy
            ticket: SEC-42
            owner: mobile-platform
            expires: #{expires.iso8601}
      YAML
    end

    it('should build what an active exception waives, with a warning Xcode shows') do
      expires = Time.now.utc.to_date + 30
      write_exception(expires)

      log, code = run('source', env: env.merge('SRCROOT' => dir))

      expect(code).to(eq(0), log)
      expect(log).to(include("warning: policy exception SEC-42 waives secrets.forbidden (mapsKey) until #{expires.iso8601}: Moving the map tiles behind our proxy"))
      expect(File.exist?(output)).to(be(true))

      log, code = run('doctor')
      expect(code).to(eq(0), log)
      expect(log).to(include("waived by SEC-42 (mobile-platform, until #{expires.iso8601})"))
    end

    it('should fail the build again once the exception has expired') do
      write_exception(Time.now.utc.to_date - 1)

      log, code = run('source')

      expect(code).to(eq(1))
      expect(log).to(include('forbidden secret names: mapsKey (maps*)'))
    end
  end

  it("should read the target's settings from Xcode's variables in a build") do
    write_policy("generation:\n  script_sandboxing: required\n  redaction: strict\n")
    xcode = env.merge('SRCROOT' => dir, 'CONFIGURATION' => 'Release', 'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO', 'OTHER_SWIFT_FLAGS' => '')

    log, code = run('source', '--redacted', env: xcode)

    expect(code).to(eq(1))
    expect(log).to(include('the user script sandbox must stay on (ENABLE_USER_SCRIPT_SANDBOXING is NO in Release)', 'secrets must be generated strict (--strict), not redacted'))

    compliant = xcode.merge('ENABLE_USER_SCRIPT_SANDBOXING' => 'YES', 'OTHER_SWIFT_FLAGS' => '$(inherited) -Werror DeprecatedDeclaration')
    log, code = run('source', '--redacted', env: compliant)
    expect(code).to(eq(0), log)
  end

  it('should refuse --allow-production and an old secure-keys') do
    write_policy("generation:\n  allow_production: false\nsecure_keys:\n  minimum_version: 99.0.0\n")

    log, code = run('source', '--allow-production')

    expect(code).to(eq(1))
    expect(log).to(include('secure-keys 99.0.0 or later is required', '--allow-production is not allowed'))
  end

  it('should build without a policy file, and read one from SECURE_KEYS_POLICY') do
    expect(run('source').last).to(eq(0))

    write_policy("analytics: required\n", name: 'org-policy.yml')
    log, code = run('source', env: env.merge('SECURE_KEYS_POLICY' => File.join(dir, 'org-policy.yml')))
    expect(code).to(eq(1))
    expect(log).to(include("The organization policy (#{File.join(dir, 'org-policy.yml')}) forbids this: analytics must be on"))

    log, code = run('source', '--policy', 'missing.yml')
    expect(code).to(eq(1))
    expect(log).to(include('The organization policy missing.yml was not found'))
  end

  it('should refuse an invalid policy instead of ignoring it') do
    write_policy("generation:\n  redacton: strict\n")

    log, code = run('source')

    expect(code).to(eq(1))
    expect(log).to(include('.secure-keys-policy.yml: generation: unknown key redacton'))
  end

  # MARK: install and phase

  it('should refuse an install the policy forbids, and leave the project alone') do
    create_project
    write_policy("generation:\n  script_sandboxing: required\n  redaction: strict\n")
    before = File.read(File.join(project_path, 'project.pbxproj'))

    log, code = run('source', 'install', '--target', 'App', '--redacted', '--disable-script-sandboxing')

    expect(code).to(eq(1))
    expect(log).to(include('ENABLE_USER_SCRIPT_SANDBOXING is NO in every configuration (--disable-script-sandboxing)', 'secrets must be generated strict (--strict), not redacted'))
    expect(File.read(File.join(project_path, 'project.pbxproj'))).to(eq(before))

    log, code = run('source', 'install', '--target', 'App', '--strict')
    expect(code).to(eq(0), log)
  end

  it('should refuse to print a phase the policy forbids') do
    write_policy("generation:\n  redaction: redacted\n")

    log, code = run('source', 'phase', '--format', 'xcodegen')

    expect(code).to(eq(1))
    expect(log).to(include('secrets must be generated redacted (--redacted), not none'))
    expect(run('source', 'phase', '--format', 'xcodegen', '--redacted').last).to(eq(0))
  end

  # MARK: doctor

  it('should report each broken rule in doctor, per target, with its fix') do
    create_project
    run('source', 'install', '--target', 'App', '--disable-script-sandboxing')
    write_policy("sources:\n  ci: [vault]\nsecrets:\n  forbidden: ['api*']\ngeneration:\n  script_sandboxing: required\n  redaction: strict\n")

    log, code = run('doctor')

    expect(code).to(eq(1))
    expect(log).to(include('Organization policy', '✗ sources', "CI builds must read secrets from vault, not 'environment'", '✗ secrets', 'forbidden secret names: apiKey (api*)'))
    expect(log).to(include('✗ generation (App)', 'ENABLE_USER_SCRIPT_SANDBOXING is NO in Release, Debug', 'secrets must be generated strict (--strict), not none'))
    expect(log).to(include('secure-keys source install --target App --strict', 'Read secrets from vault'))
    expect(log).not_to(include('api-value-123'))
  end

  it('should ask to install the phase again when it was installed before the policy, which the sandbox would hide') do
    create_project(sandboxed: true)
    run('source', 'install', '--target', 'App')
    write_policy("generation:\n  script_sandboxing: required\n")

    log, code = run('doctor')

    expect(code).to(eq(1))
    expect(log).to(include("✗ The build phase doesn't list .secure-keys-policy.yml as an input", '→ secure-keys source install --target App'))
    expect(log).not_to(include('--disable-script-sandboxing'))

    run('source', 'install', '--target', 'App')
    phase = Xcodeproj::Project.open(project_path).targets.first.shell_script_build_phases.first
    expect(phase.input_paths).to(include('$(SRCROOT)/.secure-keys-policy.yml'))
    expect(run('doctor').last).to(eq(0))
  end

  it('should pass the policy in doctor when every rule holds, and fail an invalid file') do
    write_policy("sources:\n  ci: [environment]\n")

    log, = run('doctor')
    expect(log).to(include('Organization policy', '✓ Every rule passes', '.secure-keys-policy.yml'))

    File.write(File.join(dir, '.secure-keys-policy.yml'), "version: 2\n")
    log, code = run('doctor')
    expect(code).to(eq(1))
    expect(log).to(include('✗ Policy file', 'version: must be 1'))
  end
end
