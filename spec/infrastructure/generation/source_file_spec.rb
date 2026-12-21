require 'secure_keys/domain/secrets/encrypted_secret'
require 'tmpdir'
require 'secure_keys/infrastructure/generation/source_file'
require 'secure_keys/infrastructure/generation/source_renderer'
require 'secure_keys/infrastructure/encryption/aes_gcm'

describe(SecureKeys::Infrastructure::Generation::SourceFile) do
  let(:writer) { described_class.new }

  around(:each) do |example|
    Dir.mktmpdir('secure_keys_source_file_spec') { |dir| Dir.chdir(dir) { example.run } }
  end

  it('should create missing directories and write the content') do
    writer.write(path: 'a/b/SecureKeys.swift', content: 'swift')

    expect(File.read('a/b/SecureKeys.swift')).to(eq('swift'))
  end

  it('should replace an existing file and leave no temporary files behind') do
    writer.write(path: 'out/SecureKeys.swift', content: 'old')
    writer.write(path: 'out/SecureKeys.swift', content: 'new')

    expect(File.read('out/SecureKeys.swift')).to(eq('new'))
    expect(Dir.children('out')).to(eq(['SecureKeys.swift']))
  end

  it('should make the generated file readable only by the owner') do
    writer.write(path: 'out/SecureKeys.swift', content: 'swift')

    expect(File.stat('out/SecureKeys.swift').mode & 0o777).to(eq(0o600))
  end

  it('should git-ignore the .secure-keys directory when writing inside it') do
    writer.write(path: described_class::DEFAULT_PATH, content: 'swift')

    expect(File.read('.secure-keys/.gitignore')).to(eq("*\n"))
  end

  it('should keep an existing .secure-keys/.gitignore untouched') do
    FileUtils.mkdir_p('.secure-keys')
    File.write('.secure-keys/.gitignore', "custom\n")

    writer.write(path: described_class::DEFAULT_PATH, content: 'swift')

    expect(File.read('.secure-keys/.gitignore')).to(eq("custom\n"))
  end

  it('should warn, not fail, when a sandboxed phase may not create .secure-keys/.gitignore') do
    allow(SecureKeys::Support::Logger).to(receive(:warning))
    env = { 'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES', 'SCRIPT_OUTPUT_FILE_COUNT' => '1', 'SCRIPT_OUTPUT_FILE_0' => File.expand_path(described_class::DEFAULT_PATH) }

    writer.write(path: described_class::DEFAULT_PATH, content: 'swift', env:)

    expect(File.read(described_class::DEFAULT_PATH)).to(eq('swift'))
    expect(File.exist?('.secure-keys/.gitignore')).to(be(false))
    expect(SecureKeys::Support::Logger).to(have_received(:warning).with(message: %r{can't create \.secure-keys/\.gitignore.+source install}))
  end

  it('should write a placeholder only when there is no file yet') do
    expect(writer.write_placeholder(path: described_class::DEFAULT_PATH)).to(be(true))
    expect(writer.write_placeholder(path: described_class::DEFAULT_PATH)).to(be(false))
    expect(File.read(described_class::DEFAULT_PATH)).to(eq(described_class::PLACEHOLDER))
    expect(writer.read(path: described_class::DEFAULT_PATH)).to(be_nil)
  end

  it('should not add a .gitignore when writing outside .secure-keys') do
    writer.write(path: 'Sources/SecureKeys.swift', content: 'swift')

    expect(File.exist?('Sources/.gitignore')).to(be(false))
    expect(File.exist?('.secure-keys/.gitignore')).to(be(false))
  end

  # MARK: read

  describe('#read') do
    def secret(name, value)
      cipher = SecureKeys::Infrastructure::Encryption::AesGcm.new
      SecureKeys::Domain::EncryptedSecret.from_encryption(name:, encryption: cipher.encrypt(value:), key: cipher.secure_key_bytes)
    end

    it('should read back every key, nonce and key share in file order') do
      secrets = [secret('apiKey', 'a'), secret('githubToken', '')]
      writer.write(path: 'S.swift', content: SecureKeys::Infrastructure::Generation::SourceRenderer.new(redacted: true).render(secrets:))

      previous = writer.read(path: 'S.swift')

      expect(previous.content).to(eq(File.read('S.swift')))
      expect(previous.entries.map { |entry| [entry.name, entry.key, entry.nonce] })
        .to(eq(secrets.map { |secret| [secret.name, secret.key, secret.nonce] }))
      expect(previous.entries.map { |entry| entry.shares.transpose.map { |a, b| a ^ b } }).to(eq(secrets.map(&:key)))
    end

    it('should return nil for a missing, empty or foreign file') do
      File.write('foreign.swift', "enum SecureKeys {}\n")
      File.write('empty.swift', '')

      expect(%w[missing.swift foreign.swift empty.swift].map { |path| writer.read(path:) }).to(all(be_nil))
    end

    it('should return nil when a key share is missing or truncated') do
      writer.write(path: 'S.swift', content: SecureKeys::Infrastructure::Generation::SourceRenderer.new.render(secrets: [secret('apiKey', 'a')]))
      File.write('S.swift', File.read('S.swift').sub(/(_sk0b: \[UInt8\] = \[\s*)0x\h\h, /, '\\1'))

      expect(writer.read(path: 'S.swift')).to(be_nil)
    end
  end
end
