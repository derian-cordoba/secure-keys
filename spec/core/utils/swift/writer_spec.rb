require 'tmpdir'
require 'core/utils/swift/writer'

describe SecureKeys::Swift::Writer do
  around do |example|
    Dir.mktmpdir { |directory| Dir.chdir(directory) { example.run } }
  end

  it 'writes encrypted cases and the build key into the package source target' do
    SecureKeys::Swift::Package.new.generate
    writer = described_class.new(
      mapped_keys: [{ name: 'class', value: [12], iv: [3], tag: [4] }],
      secure_key_bytes: [1, 2]
    )
    writer.write
    source = File.read(File.join(SecureKeys::Swift::Package::SOURCES, 'SecureKeys.swift'))
    expect(source).to include(
      'case `class`',
      'private let _buildKey: [UInt8] = [1, 2]',
      'SecretDecoder.decode([12], iv: [3], tag: [4], key: _buildKey)'
    )
  end

  it 'rejects duplicate Swift cases before invoking the build' do
    writer = described_class.new(mapped_keys: [{ name: 'apiKey' }] * 2, secure_key_bytes: [])
    expect { writer.write }.to raise_error(ArgumentError, /unique Swift cases/)
  end
end
