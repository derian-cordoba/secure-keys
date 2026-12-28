require 'secure_keys/domain/binary_audit/finding'

describe(SecureKeys::Domain::BinaryAudit::Finding) do
  def finding(**)
    described_class.new(severity: :critical, file: 'App.app/App', **)
  end

  it('should name the secret and the encoding, never a value') do
    expect(finding(type: :plaintext_value, name: 'apiKey', encoding: :utf16le).description).to(eq('the value of apiKey (UTF-16LE)'))
    expect(finding(type: :contiguous_key, name: 'apiKey', encoding: :raw).description).to(eq('the whole AES key of apiKey'))
    expect(finding(type: :analytics_salt, encoding: :hex).description).to(eq('the analytics salt (hex)'))
  end

  it('should locate it by file, and by byte offset when it is inside one') do
    expect(finding(type: :plaintext_value, offset: 6_844_208).location).to(eq('App.app/App+0x686f30'))
    expect(finding(type: :bundled_config_file).location).to(eq('App.app/App'))
  end
end
