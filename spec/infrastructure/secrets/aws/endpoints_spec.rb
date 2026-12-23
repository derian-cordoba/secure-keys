require 'secure_keys/infrastructure/secrets/aws/endpoints'

describe(SecureKeys::Infrastructure::Secrets::Aws::Endpoints) do
  it("should use the service's variable, then AWS_ENDPOINT_URL, then AWS's own") do
    env = { 'AWS_ENDPOINT_URL_SECRETS_MANAGER' => 'https://vpce.example/', 'AWS_ENDPOINT_URL' => 'http://localhost:4566' }

    expect(described_class.new(env:).url(:secrets_manager)).to(eq('https://vpce.example/'))
    expect(described_class.new(env:).url(:sts)).to(eq('http://localhost:4566'))
    expect(described_class.new(env: { 'AWS_ENDPOINT_URL' => ' ' }).url(:sts)).to(be_nil)
  end
end
