require 'tmpdir'
require 'secure_keys/domain/binary_audit/needle'
require 'secure_keys/infrastructure/binary/chunked_search'

describe(SecureKeys::Infrastructure::Binary::ChunkedSearch) do
  around do |example|
    Dir.mktmpdir { |dir| (@dir = dir) && example.run }
  end

  def needle(bytes, name: 'apiKey')
    SecureKeys::Domain::BinaryAudit::Needle.new(kind: :plaintext_value, name:, encoding: :utf8, bytes:)
  end

  def write(content)
    path = File.join(@dir, 'App')
    File.binwrite(path, content)
    path
  end

  it('should give each needle\'s first offset and how many times it occurs') do
    secret = needle('secret-value')
    path = write("#{"\0" * 100}secret-value#{"\xFF" * 50}secret-value".b)

    hits = described_class.new.call(path:, needles: [secret, needle('absent-value', name: 'mapsKey')])

    expect(hits.map { |hit| [hit.needle.name, hit.offset, hit.count] }).to(eq([['apiKey', 100, 2]]))
  end

  it('should find a match across two chunks, and count it once') do
    secret = needle('0123456789')
    path = write("#{'.' * 13}0123456789#{'.' * 30}".b)

    [4, 8, 16, 64].each do |chunk_bytes|
      hit = described_class.new(chunk_bytes:).call(path:, needles: [secret]).first

      expect([chunk_bytes, hit.offset, hit.count]).to(eq([chunk_bytes, 13, 1]))
    end
  end

  it('should count overlapping matches') do
    hits = described_class.new(chunk_bytes: 3).call(path: write('aaaa'), needles: [needle('aa')])

    expect(hits.first.to_h.slice(:offset, :count)).to(eq(offset: 0, count: 3))
  end
end
