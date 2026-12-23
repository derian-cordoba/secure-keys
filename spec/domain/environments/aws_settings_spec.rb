require 'secure_keys/domain/environments/aws_settings'

describe(SecureKeys::Domain::Environments::AwsSettings) do
  def parse(data)
    described_class.from_hash(environment: 'production', data:)
  end

  it('should read the secret, region, role and profile, stripped') do
    settings = parse('secret' => ' mobile/ios ', 'region' => 'us-east-1', 'role' => 'arn:aws:iam::123456789012:role/ci', 'profile' => 'mobile')

    expect(settings.to_h).to(eq(secret: 'mobile/ios', region: 'us-east-1', role: 'arn:aws:iam::123456789012:role/ci', profile: 'mobile'))
  end

  it('should take the region from the secret ARN when none is set') do
    expect(parse('secret' => 'arn:aws:secretsmanager:eu-west-1:123456789012:secret:mobile-AbCdEf').configured_region).to(eq('eu-west-1'))
    expect(parse('secret' => 'mobile/ios').configured_region).to(be_nil)
  end

  it('should prefer region: over the ARN') do
    expect(parse('secret' => 'arn:aws:secretsmanager:eu-west-1:123456789012:secret:x', 'region' => 'us-east-2').configured_region).to(eq('us-east-2'))
  end

  it('should require secret:') do
    expect { parse('region' => 'us-east-1') }
      .to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /so aws: needs secret:/))
    expect { parse(nil) }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /aws: needs secret:/))
  end

  it('should refuse a mapping that is not one, and a role that is not a role ARN') do
    expect { parse('mobile/ios') }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /aws: must be a mapping/))
    expect { parse('secret' => 'x', 'role' => 'secure-keys-ci') }
      .to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /role: must be an IAM role ARN/))
  end

  it('should keep its constants out of the Environments namespace') do
    expect(SecureKeys::Domain::Environments.const_defined?(:ARN, false)).to(be(false))
  end
end
