require 'tmpdir'
require 'secure_keys/infrastructure/generation/keys_directory'

describe(SecureKeys::Infrastructure::Generation::KeysDirectory) do
  let(:dir) { Dir.mktmpdir('secure_keys_keys_directory_spec') }
  let(:output) { File.join(dir, '.secure-keys/Generated/SecureKeys.swift') }
  let(:ignore) { File.join(dir, '.secure-keys/.gitignore') }

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  it('should write the .gitignore of the .secure-keys folder that holds the file, wherever the command runs') do
    expect(described_class.ignore(output, env: {})).to(eq(:ignored))

    expect(File.read(ignore)).to(eq("*\n"))
  end

  # /tmp is a link to /private/tmp on macOS, so Xcode's paths and the working folder can differ
  it('should find the folder through a symbolic link too') do
    link = File.join(Dir.mktmpdir('secure_keys_keys_directory_link'), 'project')
    File.symlink(dir, link)

    Dir.chdir(File.realpath(dir)) { described_class.ignore(File.join(link, '.secure-keys/Generated/SecureKeys.swift'), env: {}) }

    expect(File.read(ignore)).to(eq("*\n"))
  ensure
    FileUtils.rm_rf(File.dirname(link))
  end

  it('should keep an existing .gitignore, and ignore files outside .secure-keys') do
    FileUtils.mkdir_p(File.dirname(ignore))
    File.write(ignore, "custom\n")

    expect(described_class.ignore(output, env: {})).to(eq(:ignored))
    expect(described_class.ignore(File.join(dir, 'Sources/SecureKeys.swift'), env: {})).to(eq(:outside))
    expect(File.read(ignore)).to(eq("custom\n"))
  end

  it("should not write it from a sandboxed phase that doesn't declare it, since that fails the build") do
    env = { 'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES', 'SCRIPT_OUTPUT_FILE_COUNT' => '1', 'SCRIPT_OUTPUT_FILE_0' => output }

    expect(described_class.ignore(output, env:)).to(eq(:blocked))
    expect(File.exist?(ignore)).to(be(false))
  end

  it('should write it from a sandboxed phase that declares it as an output') do
    env = { 'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES', 'SCRIPT_OUTPUT_FILE_COUNT' => '2', 'SCRIPT_OUTPUT_FILE_0' => output, 'SCRIPT_OUTPUT_FILE_1' => ignore }

    expect(described_class.ignore(output, env:)).to(eq(:ignored))
    expect(File.read(ignore)).to(eq("*\n"))
  end
end
