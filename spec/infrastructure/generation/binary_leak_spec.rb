require 'secure_keys/domain/secrets/encrypted_secret'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'secure_keys/infrastructure/generation/source_renderer'
require 'secure_keys/infrastructure/encryption/aes_gcm'

# Compiles the generated source the way an app target would (-O, stripped) and
# checks what an attacker with the binary can read. Requires macOS and swiftc.
describe('Generated Swift binary', :swift) do
  swiftc = (`xcrun --find swiftc 2>/dev/null`.strip if RbConfig::CONFIG['host_os'].include?('darwin'))

  before(:all) do
    skip('swiftc with CryptoKit (macOS) is required') if swiftc.to_s.empty?

    @secrets = {
      'stripeSecretKey' => 'sk_live_LEAK_CANARY_7f3a9c',
      'firebaseApiKey' => 'AIzaLEAKCANARYfirebase0001',
      'default' => 'clé-🔑-秘密',
      'emptyValue' => '',
    }
    entries = @secrets.map do |name, value|
      cipher = SecureKeys::Infrastructure::Encryption::AesGcm.new
      SecureKeys::Domain::EncryptedSecret.from_encryption(name:, encryption: cipher.encrypt(value:), key: cipher.secure_key_bytes)
    end
    @keys = entries.map(&:key)

    @dir = Dir.mktmpdir('secure_keys_binary_leak_spec')
    File.write(File.join(@dir, 'SecureKeys.swift'), SecureKeys::Infrastructure::Generation::SourceRenderer.new.render(secrets: entries))

    # Every name is read three ways: the namespace property, key(for:) and key(_:) with a key path.
    # One key path is also printed, to check its description in a stripped build.
    reads = @secrets.keys.map do |name|
      "print(\"<\\(SecureKeys.`#{name}`)><\\(key(for: \\.`#{name}`))><\\(key(\\.`#{name}`))>\")"
    end

    File.write(File.join(@dir, 'main.swift'), <<~SWIFT)
      @main struct App {
          static func main() {
              #{reads.join("\n        ")}
              print(\\SecureKeys.Type.`#{@secrets.keys.first}`)
          }
      }
    SWIFT

    @binary = File.join(@dir, 'app')
    _, error, status = Open3.capture3('xcrun', '--sdk', 'macosx', 'swiftc', '-O', '-parse-as-library', 'SecureKeys.swift', 'main.swift', '-o', @binary, chdir: @dir)
    raise "swiftc failed:\n#{error}" unless status.success?

    system('strip', @binary, exception: true)
    @output = Open3.capture2(@binary).first.force_encoding('UTF-8').lines.map(&:chomp)
    @bytes = File.binread(@binary)
  end

  after(:all) do
    FileUtils.rm_rf(@dir) if @dir
  end

  it('should decrypt every value at runtime, including multibyte and empty values') do
    expect(@output.first(@secrets.size)).to(eq(@secrets.values.map { |value| "<#{value}>" * 3 }))
  end

  it('should not reveal the secret name when a key path is printed') do
    expect(@output.last).to(start_with('\\SecureKeys.Type.<computed'))
    @secrets.each_key { |name| expect(@output.last).not_to(include(name)) }
  end

  it('should not contain any plaintext value') do
    @secrets.each_value.reject(&:empty?).each do |value|
      expect(@bytes).not_to(include(value.b), "plaintext #{value.inspect} found in binary")
    end
  end

  it('should not contain any secret name') do
    @secrets.each_key do |name|
      expect(@bytes).not_to(include(name.b), "name #{name} found in binary")
    end
  end

  it('should not contain any AES key as a contiguous byte run') do
    @keys.each do |key|
      expect(@bytes).not_to(include(key.pack('C*')), 'a full AES key was found contiguously in the binary')
    end
  end
end
