require 'secure_keys/application/pull_central_policy'
require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Application::PullCentralPolicy) do
  let(:remote) { SecureKeys::Domain::Policy::BaseReference.new(url: 'https://security.example.com/base.yml') }
  let(:fetcher) { double('fetcher', call: "version: 1\n") }
  let(:cache) { double('cache', digest: 'a' * 64, write: :lock) }
  let(:policy_file) { double('policy_file', verify_download: :merged) }
  let(:now) { Time.utc(2027, 1, 2) }
  let(:pull) { described_class.new(policy_file:, fetcher:, cache:, clock: -> { now }) }

  it('should fetch, check, then keep the central policy') do
    result = pull.call(reference: remote)

    expect(result).to(have_attributes(pulled?: true, reference: remote, lock: :lock))
    expect(policy_file).to(have_received(:verify_download).with(content: "version: 1\n", reference: remote, digest: 'a' * 64))
    expect(cache).to(have_received(:write).with(reference: remote, content: "version: 1\n", fetched_at: now))
  end

  it('should keep nothing when the download does not check out') do
    allow(policy_file).to(receive(:verify_download).and_raise(SecureKeys::Domain::Policy::InvalidPolicy, 'bad'))

    expect { pull.call(reference: remote) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'bad'))
    expect(cache).not_to(have_received(:write))
  end

  it('should have nothing to pull for a path') do
    result = pull.call(reference: SecureKeys::Domain::Policy::BaseReference.new(path: '../org/base.yml'))

    expect(result.pulled?).to(be(false))
    expect(fetcher).not_to(have_received(:call))
  end
end
