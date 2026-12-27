require 'secure_keys/infrastructure/policy/base_fetcher'
require 'secure_keys/domain/policy/base_reference'
require_relative '../../helpers/fake_http_server'

describe(SecureKeys::Infrastructure::Policy::BaseFetcher) do
  let(:answers) { {} }
  let(:server) { FakeHttpServer.new { |request| answers.fetch(request.path, [404, 'missing']) } }

  after(:each) do
    server.stop
  end

  def reference(path = '/base.yml', **fields)
    SecureKeys::Domain::Policy::BaseReference.new(url: server.url(path), **fields)
  end

  def fetch(env: {}, **fields)
    described_class.new(env:).call(reference: reference(**fields))
  end

  it('should download the policy, sending the token from token_env as a bearer token') do
    answers['/base.yml'] = [200, "version: 1\n"]

    expect(fetch(env: { 'ORG_TOKEN' => 'tok-123' }, token_env: 'ORG_TOKEN')).to(eq("version: 1\n"))
    expect(server.received.last.headers).to(include('authorization' => 'Bearer tok-123'))
  end

  it("should ask for the file itself, as GitHub's API needs (application/vnd.github.raw)") do
    answers['/base.yml'] = [200, "version: 1\n"]
    fetch

    expect(server.received.last.headers['accept']).to(include('application/vnd.github.raw', 'application/yaml'))
  end

  it('should hint at the token on a 404, which hosts like GitHub answer for a private file') do
    expect { fetch(env: { 'ORG_TOKEN' => 'tok-123' }, token_env: 'ORG_TOKEN') }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /answered HTTP 404 \(is the path right, and may the token in extends.token_env read it\? A private file answers 404 on hosts like GitHub\)\z/))
    expect { fetch }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /answered HTTP 404 \(is the path right\? If the file is private, set extends.token_env\)\z/))
  end

  it('should refuse a web page, small or large, and point at the raw file') do
    answers['/page.yml'] = [200, '<!DOCTYPE html><html></html>', { 'Content-Type' => 'text/html; charset=utf-8' }]
    answers['/blob.yml'] = [200, '<html>' * 20_000, { 'Content-Type' => 'text/html' }]
    message = /answered with a web page, not a policy file: use the file's raw URL \(on GitHub, raw.githubusercontent.com\)\z/

    expect { described_class.new.call(reference: reference('/page.yml')) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, message))
    expect { described_class.new.call(reference: reference('/blob.yml')) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, message))
  end

  it('should not send a token unless asked, and refuse a missing one before calling') do
    answers['/base.yml'] = [200, "version: 1\n"]
    fetch

    expect(server.received.last.headers).not_to(have_key('authorization'))
    expect { fetch(token_env: 'ORG_TOKEN') }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /needs a token in ORG_TOKEN \(extends.token_env\), which is not set/))
    expect(server.received.size).to(eq(1))
  end

  it('should fail on an error, a redirect or a body too large, naming the address but no token or body') do
    answers['/denied.yml'] = [403, 'secret detail']
    answers['/moved.yml'] = [302, '']
    answers['/huge.yml'] = [200, 'x' * (described_class::MAX_BYTES + 1)]
    env = { 'ORG_TOKEN' => 'tok-123' }

    expect { described_class.new(env:).call(reference: reference('/denied.yml', token_env: 'ORG_TOKEN')) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, %r{\AThe organization policy http://127.0.0.1:\d+/denied.yml answered HTTP 403 \(is the token}) { |error| expect(error.message).not_to(include('tok-123', 'secret detail')) })
    expect { described_class.new.call(reference: reference('/moved.yml')) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /redirects to another address: put the final URL in extends.url/))
    expect { described_class.new.call(reference: reference('/huge.yml')) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, %r{\AThe organization policy http://127.0.0.1:\d+/huge.yml is larger than 64 KiB, the most a policy may be\z}))
    expect { described_class.new.call(reference: reference('/none.yml')) }.to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /answered HTTP 404 \(is the path right/))
  end

  it('should fail when the server is down') do
    url = server.url('/base.yml')
    server.stop

    expect { described_class.new.call(reference: SecureKeys::Domain::Policy::BaseReference.new(url:)) }
      .to(raise_error(SecureKeys::Domain::Policy::InvalidPolicy, /couldn't be reached \(127.0.0.1: /))
  ensure
    allow(server).to(receive(:stop))
  end
end
