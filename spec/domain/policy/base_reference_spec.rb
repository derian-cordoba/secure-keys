require 'secure_keys/domain/policy/organization_policy'

describe(SecureKeys::Domain::Policy::BaseReference) do
  let(:sha256) { 'a' * 64 }

  def parse(data)
    described_class.parse(data:)
  end

  it('should read a URL with its pin and token variable, and a path') do
    remote = parse('url' => 'https://security.example.com/secure-keys/base.yml?ref=main', 'sha256' => sha256.upcase, 'token_env' => 'ORG_POLICY_TOKEN')

    expect([remote.remote?, remote.sha256, remote.token_env, remote.label]).to(eq([true, sha256, 'ORG_POLICY_TOKEN', 'https://security.example.com/secure-keys/base.yml']))
    expect(parse('path' => '../org/base.yml')).to(have_attributes(remote?: false, label: '../org/base.yml'))
    expect(parse(nil)).to(be_nil)
  end

  it('should name a port that is not the default one') do
    expect(parse('url' => 'http://127.0.0.1:8080/base.yml').label).to(eq('http://127.0.0.1:8080/base.yml'))
  end

  it('should refuse anything but HTTPS, except to this machine') do
    expect { parse('url' => 'http://security.example.com/base.yml') }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "extends.url: must be an https:// URL, not 'http://security.example.com'"))
    expect { parse('url' => 'file:///etc/base.yml') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, %r{must be an https:// URL}))
    expect { parse('url' => 'https://user:secret@example.com/base.yml') }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'extends.url: must not carry credentials; use token_env:'))
    expect { parse('url' => 'https://exa mple.com') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'extends.url: is not a valid URL'))
  end

  it('should refuse an incomplete or contradictory reference') do
    expect { parse({}) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'extends: needs a url: or a path:, not both'))
    expect { parse('url' => 'https://a.example/b.yml', 'path' => 'b.yml') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /needs a url: or a path:, not both/))
    expect { parse('path' => 'b.yml', 'token_env' => 'TOKEN') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'extends.token_env: goes with url:, not path:'))
    expect { parse('url' => 'https://a.example/b.yml', 'token_env' => '$TOKEN') }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "extends.token_env: '$TOKEN' is not an environment variable name"))
    expect { parse('url' => 'https://a.example/b.yml', 'sha256' => 'abc') }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, 'extends.sha256: must be the 64 hexadecimal characters of a SHA-256'))
    expect { parse('url' => 'https://a.example/b.yml', 'branch' => 'main') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /extends: unknown key branch/))
  end

  it('should be read from a policy, and refused in a central policy that extends another') do
    local = SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'extends' => { 'path' => 'base.yml' } }, origin: 'local.yml')
    base = SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'extends' => { 'path' => 'other.yml' } }, origin: 'base.yml')

    expect(local.base.path).to(eq('base.yml'))
    expect { SecureKeys::Domain::Policy::OrganizationPolicy.merge(base:, local:) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, "local.yml (extends base.yml): extends: base.yml extends another policy; a central policy can't extend one itself"))
  end

  it('should match any digest when nothing is pinned, and only its own when pinned') do
    expect(parse('url' => 'https://a.example/b.yml').pin_matches?(digest: 'b' * 64)).to(be(true))
    expect(parse('url' => 'https://a.example/b.yml', 'sha256' => sha256).pin_matches?(digest: sha256)).to(be(true))
    expect(parse('url' => 'https://a.example/b.yml', 'sha256' => sha256).pin_matches?(digest: 'b' * 64)).to(be(false))
  end
end
