require 'tmpdir'
require 'zlib'
require 'fileutils'
require 'secure_keys/infrastructure/binary/bundle'

describe(SecureKeys::Infrastructure::Binary::Bundle) do
  around do |example|
    Dir.mktmpdir { |dir| (@dir = dir) && example.run }
  end

  def app(*files, root: File.join(@dir, 'MyApp.app'))
    files.each do |file|
      FileUtils.mkdir_p(File.dirname(File.join(root, file)))
      File.write(File.join(root, file), file)
    end
    root
  end

  # A stored (uncompressed) zip, as an .ipa is, with entries a real tool may refuse to write: an
  # entry is [name, content] or [name, target, :symlink]
  def ipa(entries, name: 'MyApp.ipa')
    locals = ''.b
    central = ''.b
    entries.each do |entry_name, content, kind|
      data = content.b
      crc = Zlib.crc32(data)
      mode = if kind == :symlink
               0o120777
             elsif entry_name.end_with?('/')
               0o40755
             else
               0o100644
             end
      attributes = mode << 16
      header = [crc, data.bytesize, data.bytesize, entry_name.bytesize].pack('VVVv')
      central << [0x02014b50, 0x031E, 20, 0, 0, 0, 0].pack('VvvvvvV').byteslice(0, 16) << header << [0, 0, 0, 0, attributes, locals.bytesize].pack('vvvvVV') << entry_name
      locals << [0x04034b50, 20, 0, 0, 0, 0].pack('Vvvvvv') << header << [0].pack('v') << entry_name << data
    end
    path = File.join(@dir, name)
    File.binwrite(path, locals + central + [0x06054b50, 0, 0, entries.length, entries.length, central.bytesize, locals.bytesize, 0].pack('VvvvvVVv'))
    path
  end

  it('should list every file of a folder, named from it') do
    root = app('MyApp', 'Info.plist', 'Frameworks/Kit.framework/Kit')

    expect(described_class.new(path: root).map(&:path).sort).to(eq(%w[MyApp.app/Frameworks/Kit.framework/Kit MyApp.app/Info.plist MyApp.app/MyApp]))
    expect(described_class.new(path: root).first.absolute).to(start_with(root))
  end

  it('should never follow a symbolic link out of the bundle') do
    outside = File.join(@dir, 'outside')
    FileUtils.mkdir_p(outside)
    File.write(File.join(outside, 'secret.txt'), 'x')
    root = app('MyApp')
    File.symlink(File.join(outside, 'secret.txt'), File.join(root, 'linked.txt'))
    File.symlink(outside, File.join(root, 'linked-folder'))

    expect(described_class.new(path: root).map(&:path)).to(eq(['MyApp.app/MyApp']))
  end

  it('should audit a single file as itself, and refuse what isn\'t there') do
    root = app('MyApp')

    expect(described_class.new(path: File.join(root, 'MyApp')).map(&:path)).to(eq(['MyApp']))
    expect { described_class.new(path: File.join(@dir, 'missing.app')) }.to(raise_error(SecureKeys::UsageError, /Nothing to audit/))
  end

  it('should audit an .xcarchive without its dSYMs, unless asked') do
    archive = File.join(@dir, 'MyApp.xcarchive')
    app('Products/Applications/MyApp.app/MyApp', 'dSYMs/MyApp.app.dSYM/Contents/Resources/DWARF/MyApp', 'Info.plist', root: archive)

    expect(described_class.new(path: archive).map(&:path).sort).to(eq(%w[MyApp.xcarchive/Info.plist MyApp.xcarchive/Products/Applications/MyApp.app/MyApp]))
    expect(described_class.new(path: archive, include_dsyms: true).count).to(eq(3))
  end

  describe('an .ipa') do
    it('should unzip it into a private folder, name files from it, and remove the folder') do
      path = ipa([['Payload/', ''], ['Payload/MyApp.app/MyApp', 'binary'], ['Payload/MyApp.app/Info.plist', 'plist']])
      folders = []

      files = described_class.new(path:).map do |file|
        folders << File.dirname(file.absolute, 3)
        [file.path, File.read(file.absolute)]
      end

      expect(files.sort).to(eq([['MyApp.ipa/Payload/MyApp.app/Info.plist', 'plist'], ['MyApp.ipa/Payload/MyApp.app/MyApp', 'binary']]))
      expect(folders.uniq.length).to(eq(1))
      expect(File.exist?(folders.first)).to(be(false))
    end

    it('should refuse an entry that would land outside its folder, before unzipping anything') do
      ['../evil.txt', 'Payload/../../evil.txt', '/tmp/evil.txt', '..\\evil.txt'].each do |entry|
        path = ipa([['Payload/MyApp.app/MyApp', 'x'], [entry, 'evil']])

        expect { described_class.new(path:).to_a }.to(raise_error(SecureKeys::UsageError, /has an entry outside its folder/))
      end
      expect(File.exist?(File.join(File.dirname(@dir), 'evil.txt'))).to(be(false))
    end

    it('should refuse an entry written through a symbolic link in the archive') do
      path = ipa([['Payload/link', @dir, :symlink], ['Payload/link/evil.txt', 'evil']])

      expect { described_class.new(path:).to_a }.to(raise_error(SecureKeys::UsageError, %r{writes Payload/link/evil.txt through a symbolic link}))
      expect(File.exist?(File.join(@dir, 'evil.txt'))).to(be(false))
    end

    it('should skip a symbolic link the archive holds, and refuse one too big to unzip') do
      path = ipa([['Payload/MyApp.app/MyApp', 'binary'], ['Payload/MyApp.app/passwd', '/etc/passwd', :symlink]])

      expect(described_class.new(path:).map(&:path)).to(eq(['MyApp.ipa/Payload/MyApp.app/MyApp']))
      expect { described_class.new(path:, maximum_bytes: 5).to_a }.to(raise_error(SecureKeys::UsageError, /unzips to \d+ bytes, more than the 5 audited/))
    end

    it('should refuse a file that isn\'t a zip') do
      path = File.join(@dir, 'Broken.ipa')
      File.write(path, 'not a zip')

      expect { described_class.new(path:).to_a }.to(raise_error(SecureKeys::UsageError, /Can't unzip Broken.ipa/))
    end
  end
end
