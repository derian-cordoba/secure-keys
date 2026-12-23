require 'secure_keys/infrastructure/secrets/aws/credential_chain'

describe(SecureKeys::Infrastructure::Secrets::Aws::CredentialChain) do
  let(:token) { double('token', available?: false, fetch: nil) }
  let(:sts) { double('sts') }
  let(:cli) { double('cli') }
  let(:role) { 'arn:aws:iam::123456789012:role/secure-keys-ci' }
  let(:assumed) { SecureKeys::Infrastructure::Secrets::Aws::Credentials.new(access_key_id: 'ASIASTS', secret_access_key: 's', session_token: 't', origin: "role #{role}") }
  let(:from_cli) { SecureKeys::Infrastructure::Secrets::Aws::Credentials.new(access_key_id: 'ASIACLI', secret_access_key: 's', origin: 'the AWS CLI (the default profile)') }

  def chain(env: {}, role: nil)
    described_class.new(role:, profile: nil, region: 'us-east-1', env:, token:, sts:, cli:)
  end

  it("should assume the role with the job's OIDC token first") do
    allow(token).to(receive_messages(available?: true, fetch: 'oidc'))
    allow(sts).to(receive(:assume_role).and_return(assumed))

    expect(chain(role:, env: { 'AWS_ACCESS_KEY_ID' => 'AKIA', 'AWS_SECRET_ACCESS_KEY' => 'x' }).fetch).to(be(assumed))
    expect(sts).to(have_received(:assume_role).with(role:, token: 'oidc', region: 'us-east-1'))
  end

  it('should take the role from AWS_ROLE_ARN') do
    allow(token).to(receive_messages(available?: true, fetch: 'oidc'))
    allow(sts).to(receive(:assume_role).and_return(assumed))

    chain(env: { 'AWS_ROLE_ARN' => role }).fetch

    expect(sts).to(have_received(:assume_role).with(role:, token: 'oidc', region: 'us-east-1'))
  end

  it('should use the key variables without a role or token, and ask STS and the CLI nothing') do
    allow(cli).to(receive(:fetch))

    credentials = chain(env: { 'AWS_ACCESS_KEY_ID' => 'AKIAENV', 'AWS_SECRET_ACCESS_KEY' => 'env-secret', 'AWS_SESSION_TOKEN' => 'env-session' }).fetch

    expect([credentials.access_key_id, credentials.session_token, credentials.origin]).to(eq(%w[AKIAENV env-session AWS_ACCESS_KEY_ID]))
    expect(cli).not_to(have_received(:fetch))
  end

  it("should fall back to the CLI's profile on a Mac, once per chain") do
    allow(cli).to(receive(:fetch).and_return(from_cli))
    store = chain(role:)

    2.times { expect(store.fetch).to(be(from_cli)) }
    expect(cli).to(have_received(:fetch).once)
  end

  it('should say what CI is missing when nothing gives credentials there') do
    allow(cli).to(receive(:fetch).and_raise(SecureKeys::Domain::SecretUnavailable, 'aws not found. Install the AWS CLI 2'))

    expect { chain(role:, env: { 'CI' => 'true' }).fetch }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable, /no OIDC token for #{role} \(GitHub Actions needs permissions: id-token: write\), no AWS_ACCESS_KEY_ID/)
    )
    expect { chain(env: { 'CI' => 'true' }).fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /no aws: role: for OIDC/))
  end

  it("should report the CLI's error as is outside CI") do
    allow(cli).to(receive(:fetch).and_raise(SecureKeys::Domain::SecretUnavailable, 'The AWS CLI has no credentials'))

    expect { chain(env: { 'CI' => 'false' }).fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, 'The AWS CLI has no credentials'))
  end
end
