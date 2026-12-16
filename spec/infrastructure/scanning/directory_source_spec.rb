require 'tmpdir'
require 'fileutils'
require 'secure_keys/interfaces/ruby_api/scanner'

describe(SecureKeys::Infrastructure::Scanning::DirectorySource) do
  let(:temp_dir) { Dir.mktmpdir('secure_keys_directory_source_spec') }
  let(:options) { { extensions: ['.rb', '.env', '.plist'], excludes: ['vendor'], max_depth: 10 } }
  let(:source) { described_class.new(options:) }
  let(:token) { "ghp_#{'a' * 36}" }

  after(:each) do
    FileUtils.rm_rf(temp_dir)
  end

  def write_fixture(name:, content:)
    path = File.join(temp_dir, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.binwrite(path, content)
    path
  end

  def scanned_files(path: temp_dir, source: self.source)
    files = []
    source.each_line(path:) { |file_path:, **| files << file_path }
    files.uniq
  end

  # MARK: dotfiles

  it('should scan a .env dotfile whose name equals a configured extension') do
    # given
    path = write_fixture(name: '.env', content: "GITHUB_TOKEN=#{token}\n")

    # then
    expect(scanned_files).to(eq([path]))
  end

  it('should scan environment variants such as .env.local') do
    # given
    path = write_fixture(name: '.env.local', content: "GITHUB_TOKEN=#{token}\n")

    # then
    expect(scanned_files).to(eq([path]))
  end

  it('should not treat an unrelated dotfile as a configured extension') do
    # given
    write_fixture(name: '.environment', content: "GITHUB_TOKEN=#{token}\n")

    # then
    expect(scanned_files).to(be_empty)
  end

  # MARK: encoding

  it('should keep scanning lines that follow an invalid UTF-8 byte sequence') do
    # given
    write_fixture(name: 'Info.plist', content: "bplist00\xFF\xFE\x00\x01 junk\ntoken = '#{token}'\n".b)
    lines = []

    # when
    source.each_line(path: temp_dir) { |line_number:, line:, **| lines << [line_number, line] }

    # then
    expect(lines.length).to(eq(2))
    expect(lines.first.last.valid_encoding?).to(be(true))
    expect(lines.last).to(eq([2, "token = '#{token}'\n"]))
  end

  it('should report a secret located after binary content in the same file') do
    # given
    write_fixture(name: 'Info.plist', content: "\xFF\xFE\xFD binary header\napi = '#{token}'\n".b)

    # when
    result = SecureKeys::Validation::Scanner.new(options:).scan_directory(path: temp_dir)

    # then
    expect(result.findings.map(&:type)).to(include(:github_token))
  end

  # MARK: root path

  it('should scan a single file when the path points at a file') do
    # given
    path = write_fixture(name: 'config.rb', content: "token = '#{token}'\n")

    # when
    count = source.each_line(path:) { |**| nil }

    # then
    expect(count).to(eq(1))
  end

  it('should raise Errno::ENOENT when the path does not exist instead of reporting a clean scan') do
    expect { source.each_line(path: File.join(temp_dir, 'missing')) { |**| nil } }.to(raise_error(Errno::ENOENT))
  end

  # MARK: traversal

  it('should only scan root-level files when max_depth is 0') do
    # given
    root = write_fixture(name: 'root.rb', content: "x = 1\n")
    write_fixture(name: 'nested/deep.rb', content: "x = 1\n")
    shallow = described_class.new(options: options.merge(max_depth: 0))

    # then
    expect(scanned_files(source: shallow)).to(eq([root]))
  end

  it('should match excludes by exact name only') do
    # given
    write_fixture(name: 'vendor/skipped.rb', content: "x = 1\n")
    kept = write_fixture(name: 'vendored/kept.rb', content: "x = 1\n")

    # then
    expect(scanned_files).to(eq([kept]))
  end

  it('should skip symlinks unless follow_symlinks is enabled') do
    # given
    target = Dir.mktmpdir('secure_keys_symlink_target')
    File.write(File.join(target, 'linked.rb'), "x = 1\n")
    File.symlink(target, File.join(temp_dir, 'link'))
    following = described_class.new(options: options.merge(follow_symlinks: true))

    # then
    expect(scanned_files).to(be_empty)
    expect(scanned_files(source: following)).to(eq([File.join(temp_dir, 'link', 'linked.rb')]))
  ensure
    FileUtils.rm_rf(target)
  end

  it('should stop at max_depth when following a symlink loop') do
    # given
    write_fixture(name: 'a.rb', content: "x = 1\n")
    File.symlink(temp_dir, File.join(temp_dir, 'loop'))
    following = described_class.new(options: options.merge(follow_symlinks: true, max_depth: 2))

    # then
    expect { scanned_files(source: following) }.not_to(raise_error)
  end
end
