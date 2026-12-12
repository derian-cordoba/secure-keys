require 'tmpdir'
require 'secure_keys/infrastructure/generation/source_file'

describe(SecureKeys::Swift::SourceFile) do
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

  it('should not add a .gitignore when writing outside .secure-keys') do
    writer.write(path: 'Sources/SecureKeys.swift', content: 'swift')

    expect(File.exist?('Sources/.gitignore')).to(be(false))
    expect(File.exist?('.secure-keys/.gitignore')).to(be(false))
  end
end
