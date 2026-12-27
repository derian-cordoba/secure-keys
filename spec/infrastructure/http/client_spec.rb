require 'secure_keys/infrastructure/http/client'
require_relative '../../helpers/fake_http_server'

describe(SecureKeys::Infrastructure::Http::Client) do
  let(:server) { FakeHttpServer.new { |request| [request.path == '/missing' ? 404 : 200, "#{request.method} #{request.body}"] } }

  after(:each) do
    server.stop
  end

  it('should send a GET without a body and a POST with one, with the headers') do
    get = described_class.new.call(url: server.url('/a'), headers: { 'X-Test' => '1' })
    post = described_class.new.call(url: server.url('/b'), body: 'payload')

    expect([get.status, get.body, get.success?]).to(eq([200, 'GET ', true]))
    expect(post.body).to(eq('POST payload'))
    expect(server.received.first.headers['x-test']).to(eq('1'))
  end

  it('should accept a body up to max_body bytes, and fail past it') do
    expect(described_class.new.call(url: server.url('/a'), max_body: 4).body).to(eq('GET '))
    expect { described_class.new.call(url: server.url('/a'), max_body: 3) }
      .to(raise_error(described_class::TooLarge, '127.0.0.1: the response is larger than 3 bytes'))
    expect(described_class::TooLarge.ancestors).to(include(described_class::Failed))
  end

  it("should say what kind of body was too large, from the response's Content-Type") do
    html = FakeHttpServer.new { [200, '<html>' * 10, { 'Content-Type' => 'text/html; charset=utf-8' }] }

    expect { described_class.new.call(url: html.url('/'), max_body: 8) }
      .to(raise_error(described_class::TooLarge) { |error| expect(error.content_type).to(eq('text/html; charset=utf-8')) })
  ensure
    html&.stop
  end

  it('should return an error status as a response') do
    expect(described_class.new.call(url: server.url('/missing')).success?).to(be(false))
  end

  it('should name only the host when the server cannot be reached') do
    port = server.url[/:(\d+)/, 1]
    server.stop

    expect { described_class.new.call(url: "http://127.0.0.1:#{port}/?token=secret") }
      .to(raise_error(described_class::Failed) { |error| expect(error.message).to(eq('127.0.0.1: ECONNREFUSED')) })
  end

  it('should trust the given certificate authorities instead of the system ones') do
    allow(Net::HTTP).to(receive(:start).and_raise(SocketError))

    expect { described_class.new(ca_file: '/etc/vault-ca.pem').call(url: 'https://vault.example.com/v1/x') }.to(raise_error(described_class::Failed))
    expect(Net::HTTP).to(have_received(:start).with('vault.example.com', 443, hash_including(use_ssl: true, ca_file: '/etc/vault-ca.pem')))
  end
end
