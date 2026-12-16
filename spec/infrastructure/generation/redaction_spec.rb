require 'secure_keys/domain/secrets/encrypted_secret'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'secure_keys/infrastructure/generation/source_renderer'
require 'secure_keys/infrastructure/encryption/aes_gcm'

# Compiles redacted-mode output and checks that secrets cannot be printed by
# accident: at runtime everything prints `<redacted>`, and at compile time the
# deprecated guards warn (or fail with -Werror DeprecatedDeclaration).
# Requires macOS and swiftc.
describe('Generated Swift in redacted mode', :swift) do
  swiftc = (`xcrun --find swiftc 2>/dev/null`.strip if RbConfig::CONFIG['host_os'].include?('darwin'))

  before(:all) do
    skip('swiftc with CryptoKit (macOS) is required') if swiftc.to_s.empty?

    @secrets = { 'demoApiKey' => 'demo-value-123', 'analyticsToken' => 'not-a-real-token' }
    entries = @secrets.map do |name, value|
      cipher = SecureKeys::Infrastructure::Encryption::AesGcm.new
      SecureKeys::Domain::EncryptedSecret.from_encryption(name:, encryption: cipher.encrypt(value:), key: cipher.secure_key_bytes)
    end

    @dir = Dir.mktmpdir('secure_keys_redaction_spec')
    File.write(File.join(@dir, 'SecureKeys.swift'), SecureKeys::Infrastructure::Generation::SourceRenderer.new(redacted: true).render(secrets: entries))
    File.write(File.join(@dir, 'main.swift'), <<~'SWIFT')
      @main struct App {
          static func main() {
              let secret = key(for: \.demoApiKey)
              print("reveal:", secret.reveal(), key(\.analyticsToken).reveal(), SecureKeys.demoApiKey.withValue { $0.count })
              print("describing:", String(describing: secret), String(reflecting: secret))
              print("collection:", [secret], Optional(secret) as Any)
              print("mixed:", secret)
              dump(secret)
          }
      }
    SWIFT
    File.write(File.join(@dir, 'guards.swift'), <<~'SWIFT')
      import os

      func leak() {
          let secret = key(for: \.demoApiKey)
          print(secret)
          debugPrint(secret)
          _ = "token \(secret)"
          if #available(iOS 14.0, macOS 11.0, *) { Logger().info("token \(secret)") }
      }
    SWIFT

    @binary = File.join(@dir, 'app')
    _, error, status = compile('main.swift', '-o', @binary)
    raise "swiftc failed:\n#{error}" unless status.success?

    system('strip', @binary, exception: true)
    @output = Open3.capture2(@binary).first.force_encoding('UTF-8')
  end

  after(:all) do
    FileUtils.rm_rf(@dir) if @dir
  end

  def compile(*args)
    Open3.capture3('xcrun', '--sdk', 'macosx', 'swiftc', '-O', '-parse-as-library', 'SecureKeys.swift', *args, chdir: @dir)
  end

  it('should return the plaintext only through reveal() and withValue') do
    expect(@output).to(include("reveal: demo-value-123 not-a-real-token #{'demo-value-123'.length}"))
  end

  it('should print <redacted> everywhere else, including dump, collections and mixed print arguments') do
    rest = @output.lines.grep_v(/\Areveal:/).join

    expect(rest).to(include('describing: <redacted> <redacted>', 'collection: [<redacted>]', 'mixed: <redacted>', '- <redacted>'))
    @secrets.each_value { |value| expect(rest).not_to(include(value)) }
  end

  it('should warn when a secret is printed, debug-printed, interpolated or logged') do
    _, error, status = compile('main.swift', 'guards.swift', '-typecheck')

    expect(status.success?).to(be(true), error)
    expect(error.scan(/guards\.swift:\d+:\d+: warning: .* is deprecated: Secrets must not be (printed|interpolated|logged)/).flatten)
      .to(eq(%w[printed printed interpolated logged]))
  end

  it('should fail the build for those calls with -Werror DeprecatedDeclaration') do
    _, error, status = compile('main.swift', 'guards.swift', '-typecheck', '-Werror', 'DeprecatedDeclaration')

    expect(status.success?).to(be(false))
    expect(error.scan(/guards\.swift:\d+:\d+: error: /).size).to(eq(4))
  end

  it('should keep secret names and values out of the stripped binary') do
    bytes = File.binread(@binary)

    (@secrets.keys + @secrets.values).each { |text| expect(bytes).not_to(include(text.b), "#{text} found in binary") }
  end
end
