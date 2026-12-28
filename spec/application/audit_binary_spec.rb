require 'tmpdir'
require 'fileutils'
require 'secure_keys/application/audit_binary'
require 'secure_keys/infrastructure/binary/bundle'
require 'secure_keys/infrastructure/binary/chunked_search'

describe(SecureKeys::Application::AuditBinary) do
  around do |example|
    Dir.mktmpdir { |dir| (@dir = dir) && example.run }
  end

  let(:values) { { 'apiKey' => 'sk_test_abcdefghijkl', 'mapsKey' => 'maps-value-123456', 'pin' => '1234' } }
  let(:source) do
    Class.new do
      def initialize(values) = @values = values
      def fetch(key:) = @values[key]
    end.new(values)
  end
  let(:key) { (100...132).to_a }
  let(:audit) { described_class.new(search: SecureKeys::Infrastructure::Binary::ChunkedSearch.new) }

  def app(files)
    root = File.join(@dir, 'MyApp.app')
    files.each do |name, content|
      FileUtils.mkdir_p(File.dirname(File.join(root, name)))
      File.binwrite(File.join(root, name), content)
    end
    SecureKeys::Infrastructure::Binary::Bundle.new(path: root)
  end

  def call(files, **)
    audit.call(files:, source:, names: values.keys, keys: { 'apiKey' => key }, **)
  end

  def found(result)
    result.findings.map { |finding| [finding.type, finding.name, finding.encoding, finding.location] }
  end

  it('should pass an app that holds none of it') do
    result = call(app('MyApp' => 'encrypted bytes only', 'Info.plist' => '<plist/>'))

    expect(result).to(have_attributes(clean?: true, findings: [], files_count: 2, too_short: ['pin'], skipped: []))
  end

  it('should find each value, key, salt and configuration file, naming only the secret and the encoding') do
    result = call(
      app(
        'MyApp' => "#{"\0" * 16}#{key.pack('C*')}",
        'Info.plist' => "<string>#{values['apiKey']}</string>",
        'en.lproj/Localizable.strings' => values['mapsKey'].encode('UTF-16LE'),
        'config.json' => %({"salt":"#{'salt-value-1234'.unpack1('H*')}"}),
        '.env' => 'apiKey=x'
      ),
      salt: 'salt-value-1234'
    )

    expect(found(result)).to(
      contain_exactly(
        [:contiguous_key, 'apiKey', :raw, 'MyApp.app/MyApp+0x10'],
        [:plaintext_value, 'apiKey', :utf8, 'MyApp.app/Info.plist+0x8'],
        [:plaintext_value, 'mapsKey', :utf16le, 'MyApp.app/en.lproj/Localizable.strings+0x0'],
        [:analytics_salt, nil, :hex, 'MyApp.app/config.json+0x9'],
        [:bundled_config_file, nil, nil, 'MyApp.app/.env']
      )
    )
    expect(result.findings.map(&:severity).uniq).to(contain_exactly(:critical, :high))
    expect(result).not_to(be_clean)
  end

  it('should report the values the source doesn\'t have as not checked') do
    values.delete('mapsKey')

    expect(audit.call(files: app('MyApp' => ''), source:, names: %w[apiKey mapsKey], keys: nil).skipped).to(eq(['mapsKey: no value in the source']))
  end

  it('should check only the files without a source, and keep the caller\'s notes') do
    result = audit.call(files: app('MyApp' => values['apiKey'], '.secure-keys.yml' => ''), source: nil, names: [], keys: nil, skipped: ['B1 (values): --no-values'])

    expect(found(result)).to(eq([[:bundled_config_file, nil, nil, 'MyApp.app/.secure-keys.yml']]))
    expect(result.skipped).to(eq(['B1 (values): --no-values']))
  end
end
