require 'secure_keys/infrastructure/secrets/vault/id_token'

describe(SecureKeys::Infrastructure::Secrets::Vault::IdToken) do
  let(:github) { double('github', available?: false) }

  it('should use SECURE_KEYS_VAULT_ID_TOKEN first') do
    token = described_class.new(audience: 'vault', env: { 'SECURE_KEYS_VAULT_ID_TOKEN' => 'gitlab-jwt' }, github:)

    expect([token.available?, token.fetch]).to(eq([true, 'gitlab-jwt']))
  end

  it("should ask GitHub Actions with the role's audience") do
    allow(github).to(receive_messages(available?: true, fetch: 'github-jwt'))

    expect(described_class.new(audience: 'https://github.com/acme', env: {}, github:).fetch).to(eq('github-jwt'))
    expect(github).to(have_received(:fetch).with(audience: 'https://github.com/acme'))
  end

  it('should have none elsewhere') do
    token = described_class.new(audience: 'vault', env: {}, github:)

    expect([token.available?, token.fetch]).to(eq([false, nil]))
  end
end
