require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'secure_keys/domain/secrets/encrypted_secret'
require 'secure_keys/domain/analytics/settings'
require 'secure_keys/infrastructure/analytics/secret_ids'
require 'secure_keys/infrastructure/encryption/aes_gcm'
require 'secure_keys/infrastructure/generation/source_renderer'

# Compiles the generated access hook and runs it: what gets reported, when, and what an
# attacker with the stripped binary can read. Requires macOS and swiftc.
ANALYTICS_SPEC_SALT = 'analytics-spec-salt-0123456789abcdef0123456789abcdef'.freeze
ANALYTICS_SPEC_SECRETS = { 'apiKey' => 'api-LEAK-CANARY-1', 'mapsKey' => 'maps-LEAK-CANARY-2' }.freeze

# Stands in for Firebase: the same module name and the same Analytics.logEvent(_:parameters:)
FIREBASE_STUB = <<~'SWIFT'.freeze
  open class Analytics {
      open class func logEvent(_ name: String, parameters: [String: Any]?) {
          let pairs = (parameters ?? [:]).map { "\($0.key)=\($0.value)" }.sorted()
          print("firebase", name, pairs.joined(separator: " "))
      }
  }
SWIFT

describe('Generated secret-access analytics', :swift) do
  swiftc = (`xcrun --find swiftc 2>/dev/null`.strip if RbConfig::CONFIG['host_os'].include?('darwin'))
  let(:salt) { ANALYTICS_SPEC_SALT }
  let(:secrets) { ANALYTICS_SPEC_SECRETS }

  before(:all) do
    skip('swiftc with CryptoKit (macOS) is required') if swiftc.to_s.empty?

    @ids = SecureKeys::Infrastructure::Analytics::SecretIds.new(salt: ANALYTICS_SPEC_SALT).assign(ANALYTICS_SPEC_SECRETS.keys)
    @dir = Dir.mktmpdir('secure_keys_analytics_runtime_spec')
  end

  after(:all) do
    FileUtils.rm_rf(@dir) if @dir
  end

  # Renders, compiles (-O, stripped) and runs +main+; returns [stdout lines, binary bytes]
  def run(label, main, redacted: false, firebase: false, configuration: 'Debug', **settings)
    entries = secrets.map do |name, value|
      cipher = SecureKeys::Infrastructure::Encryption::AesGcm.new
      SecureKeys::Domain::EncryptedSecret.from_encryption(name:, encryption: cipher.encrypt(value:), key: cipher.secure_key_bytes, access_id: @ids[name])
    end
    hook = SecureKeys::Domain::Analytics::Settings.new(enabled: true, **settings).hook(configuration:)
    dir = File.join(@dir, label)
    FileUtils.mkdir_p(dir)
    flags = firebase ? stub_firebase(dir) : []
    File.write(File.join(dir, 'SecureKeys.swift'), SecureKeys::Infrastructure::Generation::SourceRenderer.new(redacted:).render(secrets: entries, analytics: hook))
    File.write(File.join(dir, 'main.swift'), "@main struct App {\n    static func main() {\n#{main}\n    }\n}\n")

    _, error, status = Open3.capture3('xcrun', '--sdk', 'macosx', 'swiftc', '-O', '-parse-as-library', *flags, 'SecureKeys.swift', 'main.swift', '-o', 'app', chdir: dir)
    raise "swiftc failed:\n#{error}" unless status.success?

    system('strip', File.join(dir, 'app'), exception: true)
    [Open3.capture2(File.join(dir, 'app')).first.lines.map(&:chomp), File.binread(File.join(dir, 'app'))]
  end

  # Builds the stub FirebaseAnalytics module as a static library; returns the flags to link it
  def stub_firebase(dir)
    File.write(File.join(dir, 'FirebaseAnalytics.swift'), FIREBASE_STUB)
    _, error, status = Open3.capture3(
      'xcrun',
      '--sdk',
      'macosx',
      'swiftc',
      '-parse-as-library',
      '-static',
      '-emit-library',
      '-emit-module',
      '-module-name',
      'FirebaseAnalytics',
      'FirebaseAnalytics.swift',
      chdir: dir
    )
    raise "stub module failed:\n#{error}" unless status.success?

    ['-I', '.', '-L', '.', '-lFirebaseAnalytics']
  end

  def counts(lines)
    lines.grep(/\Ask_/).to_h do |line|
      id, count = line.split
      [id, count.to_i]
    end
  end

  let(:print_counts) { '        for (id, count) in local.eventCounts().sorted(by: { $0.key < $1.key }) { print(id, count) }' }

  it('should report each secret once per launch by default, and nothing before a reporter is set') do
    lines, binary = run('first', <<~SWIFT, report: :first_per_launch)
      let local = SecureKeys.Analytics.LocalReporter()
      _ = SecureKeys.apiKey
      SecureKeys.Analytics.configure(reporter: local)
      for _ in 0..<3 { _ = SecureKeys.apiKey }
      print(key(for: \\.mapsKey).utf8.count)
      #{print_counts}
    SWIFT

    # The value is checked by length: a string literal in this test program would itself put it in the binary
    expect(lines.first).to(eq(secrets['mapsKey'].bytesize.to_s))
    expect(counts(lines)).to(eq(@ids['apiKey'] => 1, @ids['mapsKey'] => 1))
    [*secrets.keys, *secrets.values, salt].each { |needle| expect(binary.include?(needle)).to(be(false), "#{needle} is in the binary") }
    expect(binary).to(include(@ids['apiKey']))
  end

  it('should report every read with every_read, on reveal() in redacted mode, not on property access') do
    lines, binary = run('every-redacted', <<~SWIFT, redacted: true, report: :every_read)
      let local = SecureKeys.Analytics.LocalReporter()
      SecureKeys.Analytics.configure(reporter: local)
      let secret = SecureKeys.apiKey
      _ = SecureKeys.mapsKey
      _ = secret.reveal()
      _ = secret.reveal()
      _ = secret.withValue { $0.count }
      #{print_counts}
      SecureKeys.Analytics.configure(reporter: SecureKeys.Analytics.LocalReporter())
      print("replaced:", local.eventCounts()[#{@ids['apiKey'].dump}] ?? 0)
    SWIFT

    expect(counts(lines)).to(eq(@ids['apiKey'] => 3))
    expect(lines.last).to(eq('replaced: 3'))
    [*secrets.keys, *secrets.values, salt].each { |needle| expect(binary.include?(needle)).to(be(false), "#{needle} is in the binary") }
  end

  it('should report nothing with a sample rate of 0, while values still decrypt') do
    lines, = run('sampled', <<~SWIFT, report: :every_read, sample_rate: 0.0)
      let local = SecureKeys.Analytics.LocalReporter()
      SecureKeys.Analytics.configure(reporter: local)
      for _ in 0..<5 { _ = SecureKeys.apiKey }
      print(SecureKeys.apiKey.utf8.count, local.eventCounts().isEmpty)
    SWIFT

    expect(lines).to(eq(["#{secrets['apiKey'].bytesize} true"]))
  end

  it('should deliver to several reporters, honour a custom policy, and stop after reset()') do
    lines, = run('composite', <<~SWIFT)
      struct OnlyAPIKey: SecureKeys.Analytics.Policy {
          func shouldReport(_ event: SecureKeys.Analytics.Event) -> Bool { event.secretID == #{@ids['apiKey'].dump} }
      }
      let first = SecureKeys.Analytics.LocalReporter()
      let second = SecureKeys.Analytics.LocalReporter()
      SecureKeys.Analytics.configure(reporters: [first, second], policy: OnlyAPIKey())
      _ = SecureKeys.apiKey
      _ = SecureKeys.apiKey
      _ = SecureKeys.mapsKey
      SecureKeys.Analytics.reset()
      _ = SecureKeys.apiKey
      print(first.eventCounts() == second.eventCounts(), first.eventCounts()[#{@ids['apiKey'].dump}] ?? 0, first.eventCounts().count)
      print(SecureKeys.Analytics.eventName, SecureKeys.Analytics.buildConfiguration)
    SWIFT

    expect(lines).to(eq(['true 2 1', 'secure_keys_access Debug']))
  end

  it('should accept the same app code in a configuration that is not listed, and report nothing') do
    lines, binary = run('release', <<~SWIFT, configuration: 'Release')
      let local = SecureKeys.Analytics.LocalReporter()
      SecureKeys.Analytics.configure(reporters: [local, SecureKeys.Analytics.LocalReporter()])
      _ = SecureKeys.apiKey
      print(SecureKeys.Analytics.isActive, local.eventCounts().isEmpty, SecureKeys.apiKey.utf8.count)
    SWIFT

    expect(lines).to(eq(["false true #{secrets['apiKey'].bytesize}"]))
    expect(binary).not_to(match(/sk_\h{16}/n))
  end

  it('should log to Firebase when the app links FirebaseAnalytics, with the ID and configuration only') do
    lines, binary = run('firebase', <<~SWIFT, firebase: true, report: :every_read, configurations: %w[Debug-Staging], configuration: 'Debug-Staging')
      SecureKeys.Analytics.configure(reporter: SecureKeys.Analytics.FirebaseReporter())
      _ = SecureKeys.apiKey
      _ = key(for: \\.mapsKey)
    SWIFT

    expect(lines).to(
      eq(
        [
          "firebase secure_keys_access configuration=Debug-Staging secret_id=#{@ids['apiKey']}",
          "firebase secure_keys_access configuration=Debug-Staging secret_id=#{@ids['mapsKey']}"
        ]
      )
    )
    [*secrets.keys, *secrets.values, salt].each { |needle| expect(binary.include?(needle)).to(be(false), "#{needle} is in the binary") }
  end

  it('should leave FirebaseReporter out when the app does not link FirebaseAnalytics') do
    _, error, status = Open3.capture3(
      'xcrun',
      '--sdk',
      'macosx',
      'swiftc',
      '-parse-as-library',
      '-typecheck',
      '-',
      stdin_data: "#{File.read(File.join(@dir, 'first', 'SecureKeys.swift'))}\nlet reporter = SecureKeys.Analytics.FirebaseReporter()\n"
    )

    expect(status.success?).to(be(false))
    expect(error).to(include('FirebaseReporter'))
  end

  it('should compile without errors under Swift 6 strict concurrency, with and without Firebase') do
    run('swift6', '        SecureKeys.Analytics.configure(reporter: SecureKeys.Analytics.FirebaseReporter())', firebase: true, report: :every_read, sample_rate: 0.5)
    dir = File.join(@dir, 'swift6')
    [[], %w[-I .]].each do |flags|
      _, error, status = Open3.capture3('xcrun', '--sdk', 'macosx', 'swiftc', '-swift-version', '6', '-parse-as-library', '-typecheck', *flags, 'SecureKeys.swift', chdir: dir)

      expect(status.success?).to(be(true), error)
      expect(error).not_to(match(/error|warning/))
    end
  end
end
