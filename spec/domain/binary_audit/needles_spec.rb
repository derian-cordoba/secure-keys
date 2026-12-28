require 'base64'
require 'secure_keys/domain/binary_audit/needles'

describe(SecureKeys::Domain::BinaryAudit::Needles) do
  let(:value) { 'sk_test_abcdefghijkl' }

  def build(**)
    described_class.new.build(**)
  end

  it('should look for each value as UTF-8, UTF-16LE and unpadded Base64') do
    needles = build(values: { 'apiKey' => value }).needles

    expect(needles.map { |needle| [needle.kind, needle.name, needle.encoding] }).to(
      eq([%i[plaintext_value apiKey utf8], %i[plaintext_value apiKey utf16le], %i[plaintext_value apiKey base64]].map { |kind, name, encoding| [kind, name.to_s, encoding] })
    )
    expect(needles.map(&:bytes)).to(eq([value.b, value.encode('UTF-16LE').b, Base64.strict_encode64(value).delete('=')]))
  end

  it('should leave out values too short to look for, and Base64 of short values') do
    set = build(values: { 'pin' => '1234567', 'mapsKey' => 'abcdefgh' })

    expect(set.too_short).to(eq(['pin']))
    expect(set.needles.map(&:encoding)).to(eq(%i[utf8 utf16le]))
  end

  it('should look for each whole 32-byte key, and the salt as text and hex') do
    key = (0...32).to_a
    needles = build(keys: { 'apiKey' => key, 'broken' => [1, 2] }, salt: 'a1b2').needles

    expect(needles.map { |needle| [needle.kind, needle.encoding] }).to(eq([%i[contiguous_key raw], %i[analytics_salt utf8], %i[analytics_salt hex]]))
    expect(needles.first.bytes).to(eq(key.pack('C*')))
    expect(needles.last.bytes).to(eq('61316232'))
  end

  it('should never show the bytes it looks for') do
    set = build(values: { 'apiKey' => value }, salt: 'salt-value-1234')

    expect([set.inspect, set.needles.map(&:inspect), set.needles.map(&:to_s), set.needles.map(&:to_h).to_s].join).not_to(include(value, 'salt-value-1234'))
  end
end
