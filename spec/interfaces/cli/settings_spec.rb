require 'secure_keys/interfaces/cli/settings'
require 'secure_keys/interfaces/cli/options'

describe(SecureKeys::CLI::Settings) do
  def settings(values = {}, env: {})
    described_class.new(options: SecureKeys::CLI::Options.new(values, env:), env:)
  end

  it('should not be CI without CI variables or --ci') do
    expect(settings.ci?).to(be(false))
    expect(settings({ ci: true }).ci?).to(be(true))
    expect(settings(env: { 'SECURE_KEYS_CI' => 'true' }).ci?).to(be(true))
  end

  it('should detect CI systems whose variables hold names, paths, versions or IDs rather than true') do
    {
      'CI' => 'true',
      'GITHUB_ACTIONS' => 'true',
      'JENKINS_URL' => 'https://jenkins.example.com/',
      'JENKINS_HOME' => '/var/lib/jenkins',
      'TEAMCITY_VERSION' => '2024.03.1',
      'GO_PIPELINE_NAME' => 'ios-app',
      'bamboo_buildKey' => 'IOS-APP-JOB1',
      'APPCENTER_BUILD_ID' => '1234',
      'CODEBUILD_BUILD_ARN' => 'arn:aws:codebuild:eu-west-1:123456789012:build/app:1',
      'GITHUB_ACTION' => '__run_2',
      'CIRCLECI' => '',
    }.each do |name, value|
      expect(settings(env: { name => value }).ci?).to(be(true), name)
    end
  end

  it('should not treat empty or explicitly false CI variables as CI') do
    expect(settings(env: { 'CI' => 'false', 'JENKINS_URL' => '', 'TRAVIS' => '0' }).ci?).to(be(false))
  end

  it('should take the identifier and delimiter from the options, then SECURE_KEYS_*, then the defaults') do
    expect([settings.identifier, settings.delimiter]).to(eq(%w[secure-keys ,]))
    expect(settings(env: { 'SECURE_KEYS_IDENTIFIER' => 'from-env' }).identifier).to(eq('from-env'))
    expect(settings({ identifier: 'from-flag', delimiter: '|' }, env: { 'SECURE_KEYS_IDENTIFIER' => 'from-env' }).then { [_1.identifier, _1.delimiter] })
      .to(eq(['from-flag', '|']))
  end

  it('should ignore bare IDENTIFIER, DELIMITER and VERBOSE variables') do
    env = { 'IDENTIFIER' => 'bare', 'DELIMITER' => '|', 'VERBOSE' => 'true' }

    expect([settings(env:).identifier, settings(env:).delimiter, settings(env:).verbose?]).to(eq(['secure-keys', ',', false]))
  end
end
