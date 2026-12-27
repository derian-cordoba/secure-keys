require 'socket'

# A tiny HTTP/1.1 server on 127.0.0.1 for specs that call AWS: it records each request and answers
# with what the handler returns ([status, body], or [status, body, headers]). One request per connection.
class FakeHttpServer
  Request = Data.define(:method, :path, :headers, :body)

  attr_reader :requests

  # @yield [Request] returns [status, body] or [status, body, headers]
  def initialize(&handler)
    @handler = handler
    @requests = Queue.new
    @server = TCPServer.new('127.0.0.1', 0)
    @thread = Thread.new { loop { serve(@server.accept) } }
    @thread.report_on_exception = false
  end

  def url(path = '/')
    "http://127.0.0.1:#{@server.addr[1]}#{path}"
  end

  # @return [Array<Request>] every request so far
  def received
    list = []
    list << @requests.pop until @requests.empty?
    list.each { |request| @requests << request }
    list
  end

  def stop
    @thread.kill
    @server.close
  end

  private

  def serve(client)
    method, path = client.gets.to_s.split
    headers = {}
    while (line = client.gets) && line != "\r\n"
      name, value = line.split(':', 2)
      headers[name.downcase] = value.strip
    end
    body = client.read(headers.fetch('content-length', '0').to_i).to_s
    request = Request.new(method:, path:, headers:, body:)
    @requests << request
    status, payload, extra = @handler.call(request)
    head = { 'Content-Length' => payload.bytesize.to_s, 'Connection' => 'close' }.merge(extra.to_h)
    client.write("HTTP/1.1 #{status} X\r\n#{head.map { |field, content| "#{field}: #{content}" }.join("\r\n")}\r\n\r\n#{payload}")
  ensure
    client&.close
  end
end
