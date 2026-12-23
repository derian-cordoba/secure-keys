require 'secure_keys/infrastructure/secrets/aws/credentials'

describe(SecureKeys::Infrastructure::Secrets::Aws::Credentials) do
  let(:credentials) { described_class.new(access_key_id: 'AKIA1234', secret_access_key: 'very-secret', session_token: 'token-value', origin: 'AWS_ACCESS_KEY_ID') }

  it('should never show the keys when inspected or printed') do
    [credentials.inspect, credentials.to_s, "Using #{credentials}"].each do |text|
      expect(text).not_to(include('AKIA1234', 'very-secret', 'token-value'))
      expect(text).to(include('origin=AWS_ACCESS_KEY_ID'))
    end
  end

  it('should be complete only with both keys') do
    expect(credentials.complete?).to(be(true))
    expect(described_class.new(access_key_id: 'AKIA', secret_access_key: '').complete?).to(be(false))
    expect(described_class.new(access_key_id: 'AKIA', secret_access_key: 'x').session_token).to(be_nil)
  end
end
