require 'open3'
require 'tmpdir'
require 'xcodeproj'
require 'openssl'
require 'json'
require 'secure_keys/infrastructure/generation/source_file'

describe('secure-keys source') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_source_cli_spec') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:ci_env) do
    {
      'SECURE_KEYS_CI' => 'true',
      'SECURE_KEYS_IDENTIFIER' => 'apiKey,github-token',
      'apiKey' => 'api-value',
      'github-token' => 'gh-value',
    }
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def run(*args, env: ci_env)
    stdout, stderr, status = Open3.capture3(env, bin, 'source', *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  # MARK: phase

  describe('phase') do
    it('should print the script by default, and touch no project') do
      log, code = run('phase')

      expect(code).to(eq(0), log)
      expect(log).to(start_with("set -e\n").and(include('${SECURE_KEYS_COMMAND:-secure-keys} source --output "$SCRIPT_OUTPUT_FILE_0"')))
      expect(Dir.children(dir)).to(be_empty)
    end

    it('should take the install options, and read .secure-keys.yml from the current folder') do
      File.write(File.join(dir, '.secure-keys.yml'), "environments:\n  development:\n    source: keychain\n")

      log, code = run('phase', '--format', 'json', '--command', 'bundle exec secure-keys', '--strict', '--environments', 'Debug=development')
      json = JSON.parse(log)

      expect(code).to(eq(0), log)
      expect(json['script']).to(include('${SECURE_KEYS_COMMAND:-bundle exec secure-keys} source --output "$SCRIPT_OUTPUT_FILE_0" --redacted'))
      expect(json['input_paths']).to(eq(['.secure-keys.yml']))
      expect(json.dig('settings', 'configurations')).to(eq('Debug' => { 'SECURE_KEYS_ENV' => 'development' }))
    end

    it('should write a placeholder for Tuist, and print only the snippet with --format') do
      log, code = run('phase', '--placeholder')
      expect(code).to(eq(0), log)
      expect(log).to(include('Wrote a placeholder .secure-keys/Generated/SecureKeys.swift'))
      expect(File.read(output)).to(eq(SecureKeys::Infrastructure::Generation::SourceFile::PLACEHOLDER))

      stdout, status = Open3.capture2(ci_env, bin, 'source', 'phase', '--placeholder', '--format', 'xcodegen', '--target', 'App', chdir: dir)
      expect(status.exitstatus).to(eq(0))
      expect(stdout).to(start_with('# In project.yml'))
    end

    it('should refuse an unknown format') do
      log, code = run('phase', '--format', 'cmake')

      expect(code).not_to(eq(0))
      expect(log).to(include('cmake'))
    end
  end

  # MARK: generate

  it('should write the hardened Swift source to the default path') do
    log, code = run

    expect(code).to(eq(0), log)
    expect(File.read(output)).to(include('internal static var `apiKey`: String', 'internal static var `githubToken`: String'))
  end

  it('should leave an up-to-date file untouched, and rewrite it when a value changes') do
    run
    File.utime(Time.at(0), Time.at(0), output)

    log, code = run
    expect(code).to(eq(0), log)
    expect(log).to(include('is up to date (2 secret(s) unchanged)'))
    expect(File.mtime(output)).to(eq(Time.at(0)))

    log, = run(env: ci_env.merge('apiKey' => 'rotated'))
    expect(log).to(include('Generated 2 secret(s)'))
    expect(File.mtime(output)).not_to(eq(Time.at(0)))
  end

  it('should write to a custom output with a public access level and custom type name') do
    _, code = run('--output', 'Gen/Keys.swift', '--access-level', 'public', '--type-name', 'AppSecrets')

    expect(code).to(eq(0))
    expect(File.read(File.join(dir, 'Gen/Keys.swift'))).to(include('public enum AppSecrets {'))
  end

  it('should exit 1 and write nothing when no secret names resolve') do
    log, code = run('--no-env-file', env: ci_env.except('SECURE_KEYS_IDENTIFIER'))

    expect(code).to(eq(1))
    expect(log).to(include('No secret names found'))
    expect(File.exist?(output)).to(be(false))
  end

  it('should exit 1 and write nothing when a secret is missing') do
    log, code = run(env: ci_env.merge('SECURE_KEYS_IDENTIFIER' => 'apiKey,missingKey'))

    expect(code).to(eq(1))
    expect(log).to(include('Missing secret: missingKey'))
    expect(File.exist?(output)).to(be(false))
  end

  it('should refuse a live production credential unless --allow-production is passed') do
    env = ci_env.merge('apiKey' => "sk_live_#{'a' * 24}")

    log, code = run(env:)
    expect(code).to(eq(1))
    expect(log).to(include('--allow-production'))

    _, code = run('--allow-production', env:)
    expect(code).to(eq(0))
  end

  it('should wrap values in SecureKeys.Secret with --redacted') do
    log, code = run('--redacted')

    expect(code).to(eq(0), log)
    expect(File.read(output)).to(include('internal static var `apiKey`: Secret {', 'internal struct Secret:'))
  end

  it('should exit 1 for names that are not valid Swift identifiers') do
    log, code = run(env: ci_env.merge('SECURE_KEYS_IDENTIFIER' => '1password,apiKey'))

    expect(code).to(eq(1))
    expect(log).to(include('not valid Swift identifiers'))
  end

  # MARK: environments

  context('with .secure-keys.yml') do
    before(:each) do
      File.write(File.join(dir, '.secure-keys.yml'), <<~YAML)
        environments:
          production:
            source: environment
            keys: [apiKey]
            server_only: [adminToken]
          locked:
            source: environment
            keys: [apiKey, adminToken]
            server_only: [adminToken]
      YAML
    end

    it('should use the keys of the environment selected with --env') do
      _, code = run('--env', 'production', env: { 'apiKey' => 'api-value' })

      expect(code).to(eq(0))
      expect(File.read(output)).to(include('`apiKey`'))
      expect(File.read(output)).not_to(include('githubToken'))
    end

    it('should select the environment from SECURE_KEYS_ENV (the Xcode build setting)') do
      _, code = run(env: { 'SECURE_KEYS_ENV' => 'production', 'apiKey' => 'api-value' })

      expect(code).to(eq(0))
    end

    it('should ignore an unrelated bare ENV variable') do
      _, code = run(env: ci_env.merge('ENV' => '/home/user/.shrc'))

      expect(code).to(eq(0))
    end

    it('should refuse server-only keys') do
      log, code = run('--env', 'locked', env: { 'apiKey' => 'a', 'adminToken' => 'b' })

      expect(code).to(eq(1))
      expect(log).to(include('Server-only secrets cannot be embedded in the app: adminToken'))
    end

    it('should exit 1 with the available environments for an unknown one') do
      log, code = run('--env', 'qa')

      expect(code).to(eq(1))
      expect(log).to(include('Available environments: production, locked'))
    end
  end

  # MARK: install

  context('install') do
    before(:each) do
      project = Xcodeproj::Project.new(File.join(dir, 'App.xcodeproj'))
      project.new_target(:application, 'App', :ios, '16.0')
      project.save
    end

    it('should install the build phase into the target') do
      log, code = run('install', '--target', 'App', '--environments', 'Debug=development,Release=production')

      expect(code).to(eq(0), log)
      target = Xcodeproj::Project.open(File.join(dir, 'App.xcodeproj')).targets.first
      expect(target.build_phases.first.display_name).to(eq('[secure-keys] Generate secrets'))
      expect(target.build_configurations.map { |config| config.build_settings['SECURE_KEYS_ENV'] }).to(contain_exactly('development', 'production'))
    end

    it('should install a redacted phase and the strict compiler flag with --strict') do
      log, code = run('install', '--target', 'App', '--strict')

      expect(code).to(eq(0), log)
      expect(log).to(include('.reveal()'))
      target = Xcodeproj::Project.open(File.join(dir, 'App.xcodeproj')).targets.first
      expect(target.build_phases.first.shell_script).to(include('source --output "$SCRIPT_OUTPUT_FILE_0" --redacted'))
      expect(target.build_configurations.map { |config| config.build_settings['OTHER_SWIFT_FLAGS'] }.uniq).to(eq(['$(inherited) -Werror DeprecatedDeclaration']))
    end

    it('should exit 1 without --target') do
      log, code = run('install')

      expect(code).to(eq(1))
      expect(log).to(include('Missing --target'))
    end

    it('should exit 1 for an unknown target') do
      log, code = run('install', '--target', 'Nope')

      expect(code).to(eq(1))
      expect(log).to(include("Target 'Nope' was not found"))
    end

    it('should install into and uninstall from a project in the Xcode 27 format') do
      FileUtils.rm_rf(File.join(dir, 'App.xcodeproj'))
      FileUtils.cp_r(File.expand_path('../../../fixtures/xcode27/Sample.xcodeproj', __dir__), dir)
      project = File.join(dir, 'Sample.xcodeproj/project.xcproj')

      log, code = run('install', '--target', 'Sample')

      expect(code).to(eq(0), log)
      expect(log).to(include("Installed the secure-keys build phase in target 'Sample' (Sample.xcodeproj)"))
      expect(JSON.parse(File.read(project), allow_trailing_comma: true).dig('targets', 0, 'build-phases', 0, 'name')).to(eq('[secure-keys] Generate secrets'))

      log, code = run('uninstall', '--target', 'Sample')

      expect(code).to(eq(0), log)
      expect(JSON.parse(File.read(project), allow_trailing_comma: true).dig('targets', 0, 'build-phases')).to(eq(%w[compile-sources frameworks resources]))
    end

    it('should exit 1 for a malformed --environments map') do
      log, code = run('install', '--target', 'App', '--environments', 'Debug')

      expect(code).to(eq(1))
      expect(log).to(include('expected Configuration=environment'))
    end
  end

  # MARK: env files

  context('with a dotenv file') do
    let(:env) { ci_env.except('apiKey', 'github-token').merge('SECURE_KEYS_ENV_FILE' => nil) }

    before(:each) do
      File.write(File.join(dir, '.env'), "apiKey=from-dotenv\nGITHUB_TOKEN=gh\n")
      File.write(File.join(dir, 'ci.env'), "apiKey=from-ci-file\nGITHUB_TOKEN=gh\n")
    end

    def value(name)
      previous = SecureKeys::Infrastructure::Generation::SourceFile.new.read(path: output)
      entry = previous.entries.find { |item| item.name == name }
      first = previous.content[/static var `#{name}`.*?_secureKeysOpen\(\s*(\[[^\]]*\]),\s*\[[^\]]*\],\s*(\[[^\]]*\])/m, 1]
      tag = previous.content[/static var `#{name}`.*?_secureKeysOpen\(\s*\[[^\]]*\],\s*\[[^\]]*\],\s*(\[[^\]]*\])/m, 1]
      bytes = ->(literal) { literal.scan(/0x(\h{2})/).flatten.map { |hex| hex.to_i(16) }.pack('C*') }
      cipher = OpenSSL::Cipher.new('aes-256-gcm').decrypt
      cipher.key = entry.key.pack('C*')
      cipher.iv = entry.nonce.pack('C*')
      cipher.auth_tag = bytes.call(tag)
      cipher.update(bytes.call(first)) + cipher.final
    end

    it('should not load ./.env unless asked (removed in 3.0)') do
      log, code = run(env:)

      expect(code).to(eq(1))
      expect(log).to(include('Missing secret: apiKey'))
      expect(log).not_to(include('DEPRECATED'))
    end

    it('should load only the file passed with --env-file, silently') do
      log, code = run('--env-file', 'ci.env', env:)

      expect(code).to(eq(0), log)
      expect(log).not_to(include('DEPRECATED'))
      expect(value('apiKey')).to(eq('from-ci-file'))
    end

    it('should keep variables that are already set over the file') do
      run('--env-file', 'ci.env', env: env.merge('apiKey' => 'from-environment'))

      expect(value('apiKey')).to(eq('from-environment'))
    end

    it('should load nothing with --no-env-file') do
      log, = run('--no-env-file', env:)

      expect(log).not_to(include('DEPRECATED'))
      expect(log).to(include('Missing secret: apiKey'))
    end

    it('should exit 1 when the explicit file is missing') do
      log, code = run('--env-file', 'nope.env', env:)

      expect(code).to(eq(1))
      expect(log).to(include("Couldn't read the env file nope.env"))
    end
  end

  # MARK: analytics

  context('with analytics on in .secure-keys.yml') do
    let(:env) { ci_env.merge('SECURE_KEYS_ANALYTICS_SALT' => 'z' * 64) }
    let(:map) { File.join(dir, '.secure-keys/access-ids.json') }

    before(:each) do
      File.write(File.join(dir, '.secure-keys.yml'), "analytics:\n  enabled: true\n")
    end

    it('should add the access hook to a Debug build and write the ID map') do
      log, code = run(env: env.merge('CONFIGURATION' => 'Debug'))

      expect(code).to(eq(0), log)
      expect(log).to(include('(analytics: first_per_launch)'))
      expect(File.read(output)).to(include('_secureKeysReport("sk_', 'protocol SecureKeysAnalyticsReporter'))
      expect(File.read(output)).not_to(include('github-token'))
      expect(JSON.parse(File.read(map))['ids'].values).to(contain_exactly('apiKey', 'github-token'))
    end

    it('should give Release builds the API without reporting or IDs, and take --configuration when run by hand') do
      log, code = run(env: ci_env.merge('CONFIGURATION' => 'Release'))
      expect(code).to(eq(0), log)
      expect(log).to(include('(analytics: not reported in Release)'))
      expect(File.read(output)).to(include('static let isActive = false', 'protocol SecureKeysAnalyticsReporter'))
      expect(File.read(output)).not_to(include('_secureKeysReport("'))
      expect(File.exist?(map)).to(be(false))

      run('--configuration', 'Debug', env:)
      expect(File.read(output)).to(include('_secureKeysReport'))
    end
  end

  # MARK: uninstall

  context('uninstall') do
    let(:project_path) { File.join(dir, 'App.xcodeproj') }

    before(:each) do
      project = Xcodeproj::Project.new(project_path)
      project.new_target(:application, 'App', :ios, '16.0')
      project.save
      Xcodeproj::Project.open(project_path).save
    end

    it('should restore the project exactly and delete the generated file with --clean') do
      before = File.read(File.join(project_path, 'project.pbxproj'))
      run('install', '--target', 'App', '--strict', '--environments', 'Debug=development')
      run('--redacted')
      expect(File.exist?(output)).to(be(true))

      log, code = run('uninstall', '--target', 'App', '--clean')

      expect(code).to(eq(0), log)
      expect(log).to(include("Removed the secure-keys build phase from target 'App'", 'Deleted .secure-keys/Generated/SecureKeys.swift'))
      expect(File.read(File.join(project_path, 'project.pbxproj'))).to(eq(before))
      expect(File.exist?(File.join(dir, '.secure-keys'))).to(be(false))
    end

    it('should keep the generated file without --clean, and report nothing to remove the second time') do
      run('install', '--target', 'App')
      run

      run('uninstall', '--target', 'App')
      log, code = run('uninstall', '--target', 'App')

      expect(code).to(eq(0), log)
      expect(log).to(include("Nothing to remove: target 'App' has no secure-keys build phase"))
      expect(File.exist?(output)).to(be(true))
    end

    it('should exit 1 without --target or for an unknown target') do
      expect(run('uninstall')).to(match([include('Missing --target'), 1]))
      expect(run('uninstall', '--target', 'Nope')).to(match([include("Target 'Nope' was not found"), 1]))
    end
  end
end
