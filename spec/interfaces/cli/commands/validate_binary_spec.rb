require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'fileutils'
require 'secure_keys/infrastructure/generation/source_file'

describe('secure-keys validate binary') do
  let(:bin) { File.expand_path('../../../../bin/secure-keys', __dir__) }
  let(:dir) { Dir.mktmpdir('secure_keys_validate_binary_spec') }
  let(:values) { { 'apiKey' => 'sk_test_canary_abcdefghij', 'mapsKey' => 'maps-canary-value-0042' } }
  let(:env) { { 'SECURE_KEYS_CI' => 'true', 'SECURE_KEYS_IDENTIFIER' => 'apiKey,mapsKey' }.merge(values) }
  let(:app) { File.join(dir, 'MyApp.app') }

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def run(*args, environment: env)
    stdout, stderr, status = Open3.capture3(environment, bin, 'validate', 'binary', *args, chdir: dir)
    [stdout + stderr, status.exitstatus]
  end

  def write(name, content)
    path = File.join(app, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.binwrite(path, content)
  end

  def generate
    _, error, status = Open3.capture3(env, bin, 'source', '--output', '.secure-keys/Generated/SecureKeys.swift', chdir: dir)
    raise "secure-keys source failed: #{error}" unless status.success?
  end

  it('should print its help') do
    log, code = run('--help')

    expect(code).to(eq(0))
    expect(log.lines.map(&:strip)).to(
      include(
        'Usage: secure-keys validate binary <app|ipa|xcarchive|xcframework> [--options]',
        '-e, --env NAME                   Environment the app was built with (default: $SECURE_KEYS_ENV)',
        '--generated PATH             The generated file that built the app (default: .secure-keys/Generated/SecureKeys.swift)',
        "--no-values                  Read no secret value or salt (a fork's pull request has none): check the keys and the files"
      )
    )
  end

  it('should be listed by validate --help') do
    stdout, = Open3.capture3(env, bin, 'validate', '--help', chdir: dir)

    expect(stdout).to(include('binary <app>  Audit a built app for secret values, keys and configuration files'))
  end

  it('should ask for the app, and refuse what isn\'t there') do
    expect(run).to(match([include('Name what to audit'), 1]))
    expect(run('Missing.app')).to(match([include('Nothing to audit at Missing.app'), 1]))
    expect(run('MyApp.ipa')).to(match([include('Nothing to audit at MyApp.ipa'), 1]))
  end

  it('should refuse a --generated file that isn\'t there') do
    write('MyApp', '')

    expect(run('MyApp.app', '--generated', 'missing.swift')).to(match([include('No generated file at missing.swift'), 1]))
  end

  it('should exit 1 on a leaked value or configuration file, naming the secret and never printing the value') do
    write('MyApp', 'code')
    write('Info.plist', "<string>#{values['apiKey']}</string>")
    write('.env', "mapsKey=#{values['mapsKey']}")

    log, code = run('MyApp.app')

    expect(code).to(eq(1))
    expect(log).to(include('✗ the value of apiKey (UTF-8): MyApp.app/Info.plist+0x8', '✗ a configuration file that must not ship: MyApp.app/.env'))
    expect(log).to(include('B2 (AES keys): no generated file at .secure-keys/Generated/SecureKeys.swift'))
    expect(log).not_to(include(values['apiKey'], values['mapsKey']))
  end

  it('should audit an .ipa, naming files inside it') do
    write('MyApp', 'code')
    write('Info.plist', values['mapsKey'])
    FileUtils.mkdir_p(File.join(dir, 'Payload'))
    FileUtils.mv(app, File.join(dir, 'Payload'))
    system('zip', '-qry', 'MyApp.ipa', 'Payload', chdir: dir, exception: true)

    log, code = run('MyApp.ipa')

    expect([code, log]).to(match([1, include('MyApp.ipa (2 files)', '✗ the value of mapsKey (UTF-8): MyApp.ipa/Payload/MyApp.app/Info.plist+0x0')]))
    expect(log).not_to(include(values['mapsKey']))
  end

  it('should read no value with --no-values, and say so') do
    write('MyApp', values['apiKey'])

    log, code = run('MyApp.app', '--no-values')

    expect([code, log]).to(match([0, include('B1 (values): --no-values', 'Nothing that must not ship was found.')]))
  end

  it('should find a whole AES key of the generated file') do
    generate
    key = SecureKeys::Infrastructure::Generation::SourceFile.new.read(path: File.join(dir, '.secure-keys/Generated/SecureKeys.swift')).entries.first
    write('MyApp', "#{"\0" * 4}#{key.key.pack('C*')}")

    log, code = run('MyApp.app')

    expect([code, log]).to(match([1, include("✗ the whole AES key of #{key.name}: MyApp.app/MyApp+0x4")]))
  end

  describe('a real build', :swift) do
    swiftc = (`xcrun --find swiftc 2>/dev/null`.strip if RbConfig::CONFIG['host_os'].include?('darwin'))

    # What secure-keys generates, compiled the way an app target would (-O, stripped): no value,
    # no whole key
    it('should pass the app secure-keys built') do
      skip('swiftc with CryptoKit (macOS) is required') if swiftc.to_s.empty?

      generate
      File.write(File.join(dir, 'main.swift'), "@main struct App { static func main() { print(SecureKeys.apiKey.count + SecureKeys.mapsKey.count) } }\n")
      FileUtils.mkdir_p(app)
      _, error, status = Open3.capture3(
        'xcrun', '--sdk', 'macosx', 'swiftc', '-O', '-parse-as-library', '.secure-keys/Generated/SecureKeys.swift', 'main.swift', '-o', 'MyApp.app/MyApp', chdir: dir
      )
      raise "swiftc failed:\n#{error}" unless status.success?

      system('strip', File.join(app, 'MyApp'), exception: true)

      expect(run('MyApp.app')).to(match([include('MyApp.app (1 file)', 'Nothing that must not ship was found.'), 0]))
    end
  end
end
