require 'secure_keys/domain/scanning/line_rule'
require 'secure_keys/domain/scanning/scan_result'
require 'secure_keys/infrastructure/scanning/sarif_report'

describe(SecureKeys::Infrastructure::Scanning::SarifReport) do
  let(:findings) do
    findings = []
    rule = SecureKeys::Domain::Scanning::LineRule.new
    rule.call(findings:, file_path: './Sources/A.swift', line_number: 3, line: %(let token = "ghp_#{'a' * 36}"))
    rule.call(findings:, file_path: 'Sources/B.swift', line_number: 8, line: %(let stripe = "sk_live_#{'b' * 24}"))
    findings
  end
  let(:report) { described_class.new.render(result: SecureKeys::Domain::Scanning::ScanResult.new(findings:, files_count: 2)) }
  let(:run) { report['runs'].first }

  it('should produce a SARIF 2.1.0 log naming secure-keys and one rule per finding type') do
    expect(report.slice('$schema', 'version')).to(eq('$schema' => described_class::SCHEMA, 'version' => '2.1.0'))
    expect(run['tool']['driver'].slice('name', 'version')).to(eq('name' => 'secure-keys', 'version' => SecureKeys::VERSION))
    expect(run['tool']['driver']['rules'].map { |rule| rule['id'] }).to(eq(%w[github_token stripe_secret_key]))
  end

  it('should locate each result with a 1-based column and a repository-relative path') do
    location = run['results'].first['locations'].first['physicalLocation']

    expect(location).to(eq('artifactLocation' => { 'uri' => 'Sources/A.swift' }, 'region' => { 'startLine' => 3, 'startColumn' => 14 }))
    expect(run['results'].map { |result| result['level'] }).to(eq(%w[error error]))
  end

  # spec/fixtures/sarif/scan.sarif was written by the report before it moved onto Reports::Sarif
  it('should render byte-for-byte the document recorded before the shared SARIF builder') do
    SecureKeys::Domain::Scanning::LineRule.new.call(findings:, file_path: 'Sources/C.swift', line_number: 1, line: %(let k = "AKIA#{'C' * 16}"))
    recorded = File.read(File.expand_path('../../fixtures/sarif/scan.sarif', __dir__)).sub('<VERSION>', SecureKeys::VERSION)

    expect("#{JSON.pretty_generate(report)}\n").to(eq(recorded))
  end

  it('should only carry masked text and a stable fingerprint') do
    expect(JSON.generate(report)).not_to(include("ghp_#{'a' * 36}", "sk_live_#{'b' * 24}"))
    expect(run['results'].first['partialFingerprints']['secureKeys/v1']).to(eq(SecureKeys::Domain::Scanning::Baseline.fingerprint(findings.first)))
  end
end
