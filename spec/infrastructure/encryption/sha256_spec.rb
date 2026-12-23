require 'secure_keys/infrastructure/encryption/sha256'

# Expected values from FIPS 180-2 (SHA-256) and RFC 4231 (HMAC-SHA256)
describe(SecureKeys::Infrastructure::Encryption::Sha256) do
  let(:hash) { described_class.new }

  it('should hash a message, and an empty one') do
    expect(hash.hexdigest(message: 'abc')).to(eq('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'))
    expect(hash.hexdigest(message: '')).to(eq('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'))
  end

  it('should compute an HMAC as hex (RFC 4231 test case 2)') do
    expect(hash.hmac_hexdigest(key: 'Jefe', message: 'what do ya want for nothing?'))
      .to(eq('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843'))
  end

  it('should compute an HMAC as raw bytes, to key the next one (RFC 4231 test case 1)') do
    digest = hash.hmac(key: "\x0b".b * 20, message: 'Hi There')

    expect(digest.bytesize).to(eq(32))
    expect(digest.unpack1('H*')).to(eq('b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7'))
  end
end
