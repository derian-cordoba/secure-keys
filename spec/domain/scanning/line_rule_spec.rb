require 'secure_keys/interfaces/ruby_api/scanner'

describe(SecureKeys::Domain::Scanning::LineRule) do
  let(:rule) { described_class.new }

  def findings_for(line)
    findings = []
    rule.call(findings:, file_path: 'file.rb', line_number: 1, line:)
    findings
  end

  # MARK: multiple matches

  it('should report every occurrence of the same secret type on one line') do
    # given
    line = %(a = "AKIAIOSFODNN7EXAMPLE"; b = "AKIAJ7QWERTYUIOPASDF")

    # when
    aws = findings_for(line).select { |finding| finding.type == :aws_access_key }

    # then
    expect(aws.map(&:column)).to(eq([5, 33]))
  end

  it('should not duplicate a finding for one occurrence') do
    expect(findings_for(%(token = "ghp_#{'a' * 36}")).count { |finding| finding.type == :github_token }).to(eq(1))
  end

  # MARK: length boundary

  it('should skip a line shorter than 10 characters') do
    expect(findings_for(%(p="12345"))).to(be_empty)
  end

  # MARK: comments

  it('should skip block comment openers and continuation lines') do
    secret = %(token = "ghp_#{'a' * 36}")

    expect(findings_for("/* #{secret}")).to(be_empty)
    expect(findings_for(" * #{secret}")).to(be_empty)
  end

  it('should still scan a secret that is followed by a trailing comment') do
    expect(findings_for(%(let token = "ghp_#{'a' * 36}" // TODO remove)).map(&:type)).to(include(:github_token))
  end

  # MARK: masking

  it('should mask a 7 character secret leaving only the first 4 characters') do
    expect(rule.mask_secret(secret: 'abcdefg')).to(eq('abcd***'))
  end

  it('should never include the raw secret in the redacted full line') do
    # given
    secret = "ghp_#{'b' * 36}"

    # when
    finding = findings_for(%(token = "#{secret}")).first

    # then
    expect(finding.full_line).not_to(include(secret))
    expect(finding.matched_text).not_to(include(secret))
  end

  # MARK: xcconfig

  def xcconfig_findings(line)
    findings = []
    rule.call(findings:, file_path: 'Config/Release.xcconfig', line_number: 3, line:)
    findings
  end

  it('should report an unquoted secret in an xcconfig build setting') do
    # given
    secret = '4f9c2b7e1d8a6035e2'

    # when
    finding = xcconfig_findings("STRIPE_SECRET_KEY = #{secret} // live\n").first

    # then
    expect(finding.type).to(eq(:xcconfig_secret))
    expect(finding.severity).to(eq(:medium))
    expect(finding.line).to(eq(3))
    expect(finding.matched_text).not_to(include(secret))
    expect(finding.full_line).not_to(include(secret))
    expect(finding.full_line).to(start_with('STRIPE_SECRET_KEY = *'))
  end

  it('should not report an xcconfig value that refers to another setting') do
    expect(xcconfig_findings('API_KEY = $(SECURE_KEYS_API_KEY)')).to(be_empty)
  end

  it('should report a known credential in an xcconfig only once') do
    # when
    types = xcconfig_findings("GITHUB_TOKEN = ghp_#{'a' * 36}").map(&:type)

    # then
    expect(types).to(eq([:github_token]))
  end

  it('should mask the xcconfig value in the line of another finding') do
    # given
    secret = '4f9c2b7e1d8a6035e2'
    line = "API_KEY = #{secret}"

    # when
    redacted = rule.redacted_line(line:, file_path: 'App.xcconfig')

    # then
    expect(redacted).to(eq("API_KEY = #{'*' * secret.length}"))
  end

  it('should not apply the xcconfig check to other files') do
    expect(findings_for('API_KEY = 4f9c2b7e1d8a6035e2')).to(be_empty)
  end
end
