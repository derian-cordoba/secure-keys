require 'secure_keys/domain/policy/facts'
require 'secure_keys/domain/policy/rules/version_rule'

describe(SecureKeys::Domain::Policy::Rules::VersionRule) do
  def messages(minimum, version)
    described_class.parse('minimum_version' => minimum).violations(SecureKeys::Domain::Policy::Facts.new(version:)).map(&:message)
  end

  it('should compare versions, not strings') do
    expect(messages('3.10.0', '3.9.2')).to(eq(['secure-keys 3.10.0 or later is required, this is 3.9.2']))
    expect(messages('3.9.0', '3.10.0')).to(be_empty)
    expect(messages('3.6.0', '3.6.0')).to(be_empty)
  end

  it('should refuse a value that is not a version') do
    expect { described_class.parse('minimum_version' => 'latest') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "secure_keys.minimum_version: 'latest' is not a version"))
  end
end
