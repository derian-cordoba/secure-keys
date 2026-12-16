require 'secure_keys/interfaces/ruby_api/scanner'

describe SecureKeys::Domain::Scanning::LineRule do
  it 'retains the surrounding line and redacts every occurrence, including overlapping matches' do
    first = "ghp_#{'a' * 36}"
    second = "ghp_#{'b' * 36}"
    findings = []
    described_class.new.call(
      findings:,
      file_path: 'sample.rb',
      line_number: 3,
      line: "publish('#{first}', '#{second}')"
    )
    expect(findings).not_to be_empty
    findings.each do |finding|
      expect(finding.full_line).to start_with("publish('")
      expect(finding.full_line).not_to include(first, second)
      expect(finding.full_line.count('*')).to eq(first.length + second.length)
    end
  end
end
