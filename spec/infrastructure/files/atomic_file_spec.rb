require 'tmpdir'
require 'secure_keys/infrastructure/files/atomic_file'

describe(SecureKeys::Infrastructure::Files::AtomicFile) do
  let(:dir) { Dir.mktmpdir('secure_keys_atomic_file_spec') }
  let(:path) { File.join(dir, 'out/file.txt') }

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  it('should create the folder, write the content with the given permissions, and leave nothing behind') do
    expect(described_class.write(path:, content: 'one', mode: 0o600)).to(eq(path))
    described_class.write(path:, content: 'two', mode: 0o600)

    expect(File.read(path)).to(eq('two'))
    expect(File.stat(path).mode & 0o777).to(eq(0o600))
    expect(Dir.children(File.dirname(path))).to(eq(['file.txt']))
  end

  # Xcode's script sandbox only lets a phase create its declared outputs and temporary files
  it('should stage the new content in the temporary folder, not next to the file') do
    staged = []
    allow(File).to(
      receive(:rename).and_wrap_original do |rename, from, to|
        staged << File.dirname(from)
        rename.call(from, to)
      end
    )

    described_class.write(path:, content: 'one', mode: 0o600)

    expect(staged).to(eq([Dir.tmpdir]))
  end

  it('should stage it next to the file when a rename across volumes fails') do
    calls = 0
    allow(File).to(
      receive(:rename).and_wrap_original do |rename, from, to|
        calls += 1
        raise Errno::EXDEV if calls == 1

        rename.call(from, to)
      end
    )

    described_class.write(path:, content: 'one', mode: 0o640)

    expect(File.read(path)).to(eq('one'))
    expect(File.stat(path).mode & 0o777).to(eq(0o640))
    expect(Dir.children(File.dirname(path))).to(eq(['file.txt']))
  end
end
