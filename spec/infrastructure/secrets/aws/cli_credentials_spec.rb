require 'json'
require 'secure_keys/infrastructure/secrets/aws/cli_credentials'

describe(SecureKeys::Infrastructure::Secrets::Aws::CliCredentials) do
  let(:runner) { double('runner') }
  let(:exported) { { 'Version' => 1, 'AccessKeyId' => 'ASIACLI', 'SecretAccessKey' => 'cli-secret', 'SessionToken' => 'cli-session' } }

  def result(status: 0, out: JSON.generate(exported), err: '')
    SecureKeys::Infrastructure::Secrets::CommandRunner::Result.new(status:, out:, err:)
  end

  def credentials(profile: nil)
    described_class.new(profile:, runner:, env: { 'PATH' => '' }, search_path: [])
  end

  it("should read the profile's credentials with aws configure export-credentials") do
    allow(runner).to(receive(:call).and_return(result))

    fetched = credentials(profile: 'mobile').fetch

    expect([fetched.access_key_id, fetched.secret_access_key, fetched.session_token]).to(eq(%w[ASIACLI cli-secret cli-session]))
    expect(fetched.origin).to(eq('the AWS CLI (profile mobile)'))
    expect(runner).to(have_received(:call).with(argv: %w[aws configure export-credentials --format process --profile mobile], timeout: 30))
  end

  it('should leave the profile to the CLI when none is set') do
    allow(runner).to(receive(:call).and_return(result))

    expect(credentials.fetch.origin).to(eq('the AWS CLI (the default profile)'))
    expect(runner).to(have_received(:call).with(argv: %w[aws configure export-credentials --format process], timeout: 30))
  end

  it("should report the CLI's first error line, such as an expired SSO session") do
    allow(runner).to(receive(:call).and_return(result(status: 255, out: '', err: "\nThe SSO session associated with this profile has expired.\nmore\n")))

    expect { credentials(profile: 'mobile').fetch }.to(
      raise_error(SecureKeys::Domain::SecretUnavailable, 'The AWS CLI has no credentials for profile mobile (exit 255: The SSO session associated with this profile has expired.)')
    )
  end

  it('should not quote output that is not credentials') do
    allow(runner).to(receive(:call).and_return(result(out: 'AKIA-leaked not json')))

    expect { credentials.fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable) { |error| expect(error.message).not_to(include('AKIA-leaked')) })
  end

  it('should explain how to install the CLI when it is missing') do
    allow(runner).to(receive(:call).and_raise(SecureKeys::Infrastructure::Secrets::CommandRunner::NotFound))

    expect { credentials.fetch }.to(raise_error(SecureKeys::Domain::SecretUnavailable, /aws not found. Install the AWS CLI 2/))
  end
end
