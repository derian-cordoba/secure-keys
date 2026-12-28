require 'secure_keys/domain/binary_audit/bundled_file_rule'

describe(SecureKeys::Domain::BinaryAudit::BundledFileRule) do
  it('should flag configuration files that must never ship') do
    paths = %w[
      App.app/.env App.app/.env.production App.app/config/.secure-keys.yml App.app/.secure-keys-policy.yml
      App.app/.secure-keys/access-ids.json App.app/Release.xcconfig
    ]

    expect(paths.map { |file| described_class.new.call(file:)&.to_h&.slice(:type, :severity, :file) }).to(
      eq(paths.map { |file| { type: :bundled_config_file, severity: :high, file: } })
    )
  end

  it('should leave the app\'s own files alone') do
    paths = %w[App.app/App App.app/Info.plist App.app/environment.json App.app/.envoy App.app/secure-keys.yml.txt]

    expect(paths.map { |file| described_class.new.call(file:) }).to(all(be_nil))
  end
end
