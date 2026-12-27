require 'tmpdir'
require 'secure_keys/infrastructure/policy/policy_cache'
require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Infrastructure::Policy::PolicyCache) do
  let(:dir) { Dir.mktmpdir('secure_keys_policy_cache_spec') }
  let(:cache) { described_class.new(directory: dir) }
  let(:content) { "version: 1\nanalytics: forbidden\n" }
  let(:digest) { OpenSSL::Digest.hexdigest('SHA256', content) }

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def reference(**fields)
    SecureKeys::Domain::Policy::BaseReference.new(url: 'https://security.example.com/base.yml', **fields)
  end

  it('should keep the policy and its lock in the git-ignored .secure-keys folder, and read it back') do
    lock = SecureKeys::Infrastructure::Policy::PolicyLock.new(url: 'https://security.example.com/base.yml', sha256: digest, fetched_at: Time.utc(2027, 1, 2, 3, 4, 5))
    expect(cache.write(reference:, content:, fetched_at: Time.utc(2027, 1, 2, 3, 4, 5))).to(eq(lock))

    expect(cache.read(reference:)).to(eq(content))
    expect(cache.lock).to(eq(lock))
    expect(JSON.parse(File.read(File.join(dir, described_class::LOCK_PATH)))).to(eq('url' => lock.url, 'sha256' => digest, 'fetched_at' => '2027-01-02T03:04:05Z'))
    expect(File.read(File.join(dir, '.secure-keys/.gitignore'))).to(eq("*\n"))
  end

  it('should fail closed without a copy, or with one pulled from another URL') do
    expect { cache.read(reference:) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "The organization policy extends https://security.example.com/base.yml, which hasn't been fetched: run 'secure-keys policy pull'"))

    cache.write(reference: SecureKeys::Domain::Policy::BaseReference.new(url: 'https://old.example.com/base.yml'), content:, fetched_at: Time.now)
    expect { cache.read(reference:) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, %r{was fetched from https://old.example.com/base.yml, not https://security.example.com/base.yml}))
  end

  it('should refuse a copy edited after it was pulled, or one that does not match the pin') do
    cache.write(reference:, content:, fetched_at: Time.now)
    File.write(File.join(dir, described_class::BASE_PATH), "version: 1\n")

    expect { cache.read(reference:) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, %r{\.secure-keys/policy/base\.yml changed after it was fetched}))
    expect { cache.read(reference: reference(sha256: digest)) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /doesn't match extends.sha256 \(it is [0-9a-f]{64}\)/))

    cache.write(reference:, content:, fetched_at: Time.now)
    expect(cache.read(reference: reference(sha256: digest))).to(eq(content))
  end

  it('should have no lock for an unreadable one') do
    FileUtils.mkdir_p(File.join(dir, described_class::DIRECTORY))
    File.write(File.join(dir, described_class::LOCK_PATH), '{')

    expect(cache.lock).to(be_nil)
    File.write(File.join(dir, described_class::LOCK_PATH), '{"url": "https://security.example.com/base.yml"}')
    expect(cache.lock).to(be_nil)
  end
end
