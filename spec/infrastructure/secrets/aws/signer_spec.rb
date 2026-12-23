require 'secure_keys/infrastructure/secrets/aws/credentials'
require 'secure_keys/infrastructure/secrets/aws/signer'

# The expected signatures come from AWS's Signature Version 4 test suite
describe(SecureKeys::Infrastructure::Secrets::Aws::Signer) do
  let(:credentials) do
    SecureKeys::Infrastructure::Secrets::Aws::Credentials.new(access_key_id: 'AKIDEXAMPLE', secret_access_key: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY')
  end
  let(:signer) { described_class.new(service: 'service', region: 'us-east-1', clock: -> { Time.utc(2015, 8, 30, 12, 36, 0) }) }

  def signature(method, url)
    signer.sign(method:, url:, headers: {}, body: '', credentials:)['authorization'][/Signature=(\h+)/, 1]
  end

  it('should match get-vanilla') do
    expect(signature('GET', 'https://example.amazonaws.com/')).to(eq('5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31'))
  end

  it('should match post-vanilla') do
    expect(signature('POST', 'https://example.amazonaws.com/')).to(eq('5da7c1a2acd57cee7505fc6676e4e544621c30862966e37dddb68e92efbe5d6b'))
  end

  it('should match get-vanilla-query-order-key-case, sorting the query') do
    expect(signature('GET', 'https://example.amazonaws.com/?Param2=value2&Param1=value1')).to(eq('b97d918cfa904a5beff61c982a1b6f458b799221646efd99d3219ec94cdf2500'))
  end

  it('should add the date, the scope and the session token, and sign them') do
    with_token = SecureKeys::Infrastructure::Secrets::Aws::Credentials.new(access_key_id: 'AKID', secret_access_key: 'secret', session_token: 'token')

    headers = signer.sign(method: 'POST', url: 'https://example.amazonaws.com/', headers: { 'X-Amz-Target' => 'a.B' }, body: '{}', credentials: with_token)

    expect(headers).to(include('x-amz-date' => '20150830T123600Z', 'x-amz-security-token' => 'token', 'x-amz-target' => 'a.B', 'host' => 'example.amazonaws.com'))
    expect(headers['authorization']).to(start_with('AWS4-HMAC-SHA256 Credential=AKID/20150830/us-east-1/service/aws4_request, SignedHeaders=host;x-amz-date;x-amz-security-token;x-amz-target, '))
  end

  it('should sign the port of an endpoint on a non-default one') do
    headers = signer.sign(method: 'POST', url: 'http://127.0.0.1:4566/', headers: {}, body: '', credentials:)

    expect(headers['host']).to(eq('127.0.0.1:4566'))
  end
end
