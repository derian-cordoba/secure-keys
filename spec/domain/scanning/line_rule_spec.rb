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
end
