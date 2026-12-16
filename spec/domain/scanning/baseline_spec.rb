require 'tmpdir'
require 'secure_keys/domain/scanning/line_rule'
require 'secure_keys/domain/scanning/scan_result'
require 'secure_keys/application/scan_source'
require 'secure_keys/infrastructure/scanning/baseline_file'

describe(SecureKeys::Domain::Scanning::Baseline) do
  let(:token) { "ghp_#{'a' * 36}" }

  def finding(line: %(let legacy = "#{token}"), file: 'Sources/A.swift', number: 1)
    findings = []
    SecureKeys::Domain::Scanning::LineRule.new.call(findings:, file_path: file, line_number: number, line:)
    findings.first
  end

  it('should fingerprint the file, type and masked line, never the raw secret') do
    fingerprint = described_class.fingerprint(finding)

    expect(fingerprint).to(match(/\A\h{64}\z/))
    expect(fingerprint).not_to(eq(Digest::SHA256.hexdigest(token)))
    expect(described_class.fingerprint(finding(number: 40))).to(eq(fingerprint))
    expect(described_class.fingerprint(finding(file: './Sources/A.swift'))).to(eq(fingerprint))
    expect(described_class.fingerprint(finding(line: %(let renamed = "#{token}")))).not_to(eq(fingerprint))
    expect(described_class.fingerprint(finding(file: 'Sources/B.swift'))).not_to(eq(fingerprint))
  end

  it('should split findings into new and accepted ones') do
    accepted = finding
    fresh = finding(line: %(let other = "ghp_#{'b' * 36}"))
    baseline = described_class.new(fingerprints: [described_class.fingerprint(accepted)])

    expect(baseline.partition([accepted, fresh])).to(eq([[fresh], [accepted]]))
  end

  it('should let a scan result leave out accepted findings') do
    baseline = described_class.new(fingerprints: [described_class.fingerprint(finding)])
    result = SecureKeys::Domain::Scanning::ScanResult.new(findings: [finding], files_count: 1).excluding(baseline:)

    expect([result.clean?, result.accepted.length, result.to_h[:accepted_by_baseline]]).to(eq([true, 1, 1]))
  end

  describe(SecureKeys::Infrastructure::Scanning::BaselineFile) do
    around(:each) do |example|
      Dir.mktmpdir('secure_keys_baseline_spec') { |dir| Dir.chdir(dir) { example.run } }
    end

    let(:file) { described_class.new }

    it('should write a reviewable file without secrets and read it back') do
      file.write(findings: [finding, finding(number: 9)])

      expect(File.read(file.path)).not_to(include(token))
      expect(JSON.parse(File.read(file.path))['findings'].map { |entry| entry.slice('file', 'line', 'type') })
        .to(eq([{ 'file' => 'Sources/A.swift', 'line' => 1, 'type' => 'github_token' }]))
      expect(file.read.partition([finding]).last.length).to(eq(1))
    end

    it('should read a missing file as an empty baseline, and refuse a file that is not one') do
      expect(file.read).to(be_empty)

      File.write(file.path, '{"something": "else"}')
      expect { file.read }.to(raise_error(described_class::Error, /not a secure-keys baseline/))
      File.write(file.path, 'not json')
      expect { file.read }.to(raise_error(described_class::Error))
    end
  end
end

describe(SecureKeys::Application::ScanSource) do
  it('should skip lines marked secure-keys:ignore') do
    source = Object.new
    def source.each_line
      yield(file_path: 'A.swift', line_number: 1, line: %(let a = "ghp_#{'a' * 36}" // secure-keys:ignore))
      yield(file_path: 'A.swift', line_number: 2, line: %(let b = "ghp_#{'b' * 36}"))
      1
    end

    result = described_class.new(rule: SecureKeys::Domain::Scanning::LineRule.new).call(source:)

    expect(result.findings.map(&:line)).to(eq([2]))
  end
end
