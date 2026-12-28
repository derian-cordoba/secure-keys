require 'secure_keys/domain/binary_audit/audit_result'

describe(SecureKeys::Domain::BinaryAudit::Result) do
  def finding(severity:)
    SecureKeys::Domain::BinaryAudit::Finding.new(type: :plaintext_value, severity:, file: 'App.app/App')
  end

  it('should fail on a high or critical finding only') do
    expect(described_class.new(findings: [finding(severity: :warning)])).to(be_clean)
    expect(described_class.new(findings: [finding(severity: :high)])).not_to(be_clean)
    expect(described_class.new(findings: [finding(severity: :critical)])).not_to(be_clean)
  end

  it('should be clean with nothing found') do
    expect(described_class.new).to(have_attributes(clean?: true, findings: [], skipped: [], too_short: [], files_count: 0))
  end
end
