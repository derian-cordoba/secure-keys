require 'json'
require 'secure_keys/domain/policy/base_reference'
require 'secure_keys/infrastructure/policy/policy_lock'

describe(SecureKeys::Infrastructure::Policy::PolicyLock) do
  let(:lock) { described_class.new(url: 'https://security.example.com/base.yml', sha256: 'a' * 64, fetched_at: Time.utc(2027, 1, 2, 3, 4, 5)) }

  it('should read back what it writes') do
    expect(described_class.parse(json: lock.serialize)).to(eq(lock))
    expect(JSON.parse(lock.serialize)).to(eq('url' => lock.url, 'sha256' => lock.sha256, 'fetched_at' => '2027-01-02T03:04:05Z'))
  end

  it('should have no lock without a url and a sha256, and no date for a bad one') do
    expect(described_class.parse(json: '[]')).to(be_nil)
    expect(described_class.parse(json: '{"url": "https://a.example/b.yml"}')).to(be_nil)
    expect(described_class.parse(json: '{')).to(be_nil)
    expect(described_class.parse(json: JSON.generate(url: lock.url, sha256: lock.sha256, fetched_at: 'yesterday')).fetched_at).to(be_nil)
  end

  it('should tell whether it records a copy of a reference') do
    expect(lock.for?(reference: SecureKeys::Domain::Policy::BaseReference.new(url: 'https://security.example.com/base.yml?ref=main'))).to(be(true))
    expect(lock.for?(reference: SecureKeys::Domain::Policy::BaseReference.new(url: 'https://other.example.com/base.yml'))).to(be(false))
  end
end
