require 'secure_keys/infrastructure/encryption/aes_gcm'

describe(SecureKeys::Infrastructure::Encryption::AesGcm) do
  let(:cipher) { described_class.new }

  def decrypt(payload, key_bytes: cipher.secure_key_bytes)
    decipher = OpenSSL::Cipher.new('aes-256-gcm').decrypt
    decipher.key = key_bytes.pack('C*')
    decipher.iv = payload[:iv].pack('C*')
    decipher.auth_tag = payload[:tag].pack('C*')
    (decipher.update(payload[:value].pack('C*')) + decipher.final).force_encoding('UTF-8')
  end

  it('should round-trip an ASCII value') do
    expect(decrypt(cipher.encrypt(value: 'sk_live_abc123'))).to(eq('sk_live_abc123'))
  end

  it('should round-trip multibyte UTF-8 values') do
    value = 'clé-🔑-秘密'

    expect(decrypt(cipher.encrypt(value:))).to(eq(value))
  end

  it('should round-trip an empty value') do
    payload = cipher.encrypt(value: '')

    expect(payload[:value]).to(eq([]))
    expect(decrypt(payload)).to(eq(''))
  end

  it('should use a 32 byte key, 12 byte IV and 16 byte tag') do
    payload = cipher.encrypt(value: 'value')

    expect(cipher.secure_key_bytes.length).to(eq(32))
    expect(payload[:iv].length).to(eq(12))
    expect(payload[:tag].length).to(eq(16))
  end

  it('should use a fresh IV for every value encrypted by the same instance') do
    ivs = Array.new(5) { cipher.encrypt(value: 'same').fetch(:iv) }

    expect(ivs.uniq.length).to(eq(5))
  end

  it('should still decrypt each value after several encryptions with the same instance') do
    first = cipher.encrypt(value: 'first')
    second = cipher.encrypt(value: 'second')

    expect([decrypt(first), decrypt(second)]).to(eq(%w[first second]))
  end

  it('should generate a different key per instance') do
    expect(described_class.new.secure_key_bytes).not_to(eq(described_class.new.secure_key_bytes))
  end

  it('should reject a tampered ciphertext') do
    payload = cipher.encrypt(value: 'secret')
    payload[:value][0] ^= 0xFF

    expect { decrypt(payload) }.to(raise_error(OpenSSL::Cipher::CipherError))
  end

  it('should reproduce an encryption exactly from the same key and nonce') do
    original = cipher.encrypt(value: 'value')
    replay = described_class.new(key: cipher.secure_key_bytes).encrypt(value: 'value', iv: original[:iv])

    expect(replay).to(eq(original))
  end
end
