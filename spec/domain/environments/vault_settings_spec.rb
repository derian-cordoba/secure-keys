require 'secure_keys/domain/environments/vault_settings'

describe(SecureKeys::Domain::Environments::VaultSettings) do
  def parse(data)
    described_class.from_hash(environment: 'production', data:)
  end

  it('should apply the defaults: mount secret, KV v2, auth mount jwt, audience vault') do
    settings = parse('path' => 'mobile/ios/production')

    expect(settings.to_h).to(
      eq(address: nil, path: 'mobile/ios/production', mount: 'secret', kv_version: 2, namespace: nil, role: nil, auth_mount: 'jwt', audience: 'vault')
    )
    expect(settings.location).to(eq('secret/mobile/ios/production'))
  end

  it('should read every field, trimming slashes') do
    settings = parse(
      'address' => 'https://vault.example.com:8200/',
      'path' => '/mobile/ios/',
      'mount' => '/kv/',
      'kv_version' => '1',
      'namespace' => 'admin',
      'role' => 'secure-keys-ci',
      'auth_mount' => 'github-jwt',
      'audience' => 'https://github.com/acme'
    )

    expect(settings.to_h).to(
      eq(
        address: 'https://vault.example.com:8200',
        path: 'mobile/ios',
        mount: 'kv',
        kv_version: 1,
        namespace: 'admin',
        role: 'secure-keys-ci',
        auth_mount: 'github-jwt',
        audience: 'https://github.com/acme'
      )
    )
  end

  it('should require path:') do
    expect { parse('address' => 'https://vault.example.com') }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /so vault: needs path:/))
    expect { parse(nil) }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /vault: needs path:/))
  end

  it('should refuse a non-mapping, an unknown KV version and an address without a scheme') do
    expect { parse('mobile/ios') }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /vault: must be a mapping/))
    expect { parse('path' => 'x', 'kv_version' => 3) }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /kv_version: must be 1 or 2/))
    expect { parse('path' => 'x', 'kv_version' => 'two') }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, /kv_version: must be 1 or 2/))
    expect { parse('path' => 'x', 'address' => 'vault.example.com') }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, %r{must start with https://}))
  end
end
