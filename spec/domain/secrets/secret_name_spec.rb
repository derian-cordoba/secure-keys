require 'secure_keys/domain/secrets/secret_name'

describe(SecureKeys::Domain::SecretName) do
  def swift_name(value)
    described_class.new(value:).swift_name
  end

  it('should strip surrounding whitespace from the raw name') do
    expect(described_class.new(value: "  apiKey \n").value).to(eq('apiKey'))
  end

  it('should return an empty Swift name for blank or separator-only input') do
    expect(swift_name('')).to(eq(''))
    expect(swift_name('-_-')).to(eq(''))
  end

  it('should map different spellings of the same key to the same Swift name') do
    expect(%w[api_key API_KEY api-key apiKey].map { |value| swift_name(value) }.uniq).to(eq(['apiKey']))
  end

  # Pins current behaviour: a leading separator produces an upper-case first letter.
  it('should drop a leading separator') do
    expect(swift_name('_api_key')).to(eq('ApiKey'))
  end

  # Pins current behaviour: acronyms are not split into separate words.
  it('should keep acronyms as a single lower-cased word') do
    expect(swift_name('myURLKey')).to(eq('myUrlkey'))
  end

  it('should keep a leading digit so the writer can reject the invalid identifier') do
    expect(swift_name('1password')).to(eq('1password'))
  end
end
