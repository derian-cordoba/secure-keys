require 'secure_keys/domain/scanning/sink_rule'
require 'secure_keys/domain/scanning/line_rule'

describe(SecureKeys::Domain::Scanning::SinkRule) do
  let(:rule) { described_class.new }

  def findings_for(line, rule: self.rule)
    findings = []
    rule.call(findings:, file_path: 'App.swift', line_number: 7, line:)
    findings
  end

  it('should flag secrets read inside print and debug calls') do
    [
      'print(key(for: \.apiKey))',
      'debugPrint("token", key(\.apiKey))',
      'dump(SecureKeys.apiKey)',
      'NSLog("%@", key(for: .apiKey))',
      'assertionFailure("bad \(key(for: \.apiKey).reveal())")',
      'print("\("apiKey".secretKey.decryptedValue)")'
    ].each do |line|
      expect(findings_for(line).map(&:type)).to(eq([:secret_logged]), line)
    end
  end

  it('should flag secrets passed to Logger-style calls') do
    ['logger.info("key \(key(for: \.apiKey))")', 'Self.log.error("\(SecureKeys.apiKey)")', 'Logger().debug("\(secret.reveal())")'].each do |line|
      expect(findings_for(line).size).to(eq(1), line)
    end
  end

  it('should report the position and a description without the secret value') do
    finding = findings_for('    print(key(for: \.apiKey))').first

    expect([finding.line, finding.column, finding.severity]).to(eq([7, 4, :high]))
    expect(finding.matched_text).to(eq('print(… key(for: \.apiKey) …)'))
  end

  it('should not flag secrets used outside logging, logging without secrets, or comments') do
    [
      'request.setValue(key(for: \.apiKey).reveal(), forHTTPHeaderField: "Authorization")',
      'print("Loaded configuration")',
      'logger.info("Started")',
      '// print(key(for: \.apiKey))',
      'let value = SecureKeys.apiKey; print(value.count)'
    ].each do |line|
      expect(findings_for(line)).to(be_empty, line)
    end
  end

  it('should follow a custom namespace name') do
    custom = described_class.new(type_name: 'AppSecrets')

    expect(findings_for('print(AppSecrets.apiKey)', rule: custom).size).to(eq(1))
    expect(findings_for('print(SecureKeys.apiKey)', rule: custom)).to(be_empty)
  end

  it('should run every rule of a composite on the same line') do
    composite = SecureKeys::Domain::Scanning::CompositeRule.new(rule, SecureKeys::Domain::Scanning::LineRule.new)
    line = %(print(key(for: \\.apiKey), "ghp_#{'a' * 36}"))

    expect(findings_for(line, rule: composite).map(&:type)).to(contain_exactly(:secret_logged, :github_token))
  end

  it('should mask hard-coded credentials in the line it reports') do
    line = %(print("sk_live_#{'a' * 24} \\(SecureKeys.apiKey)"))

    finding = findings_for(line).first

    expect(finding.type).to(eq(:secret_logged))
    expect(finding.full_line).not_to(include('sk_live_'))
    expect(finding.full_line).to(include('SecureKeys.apiKey'))
  end
end
