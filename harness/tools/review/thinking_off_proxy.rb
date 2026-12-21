require "json"
require "openssl"
require "socket"
require "uri"

module Review
  class ThinkingOffProxy
    HOP_HEADERS = %w[host content-length connection transfer-encoding accept-encoding].freeze
    MESSAGES_PATH = "/v1/messages"

    def self.with_ai_env(env, command: env["REVIEW_AI"])
      proxy = for_env(env, command)
      return yield({}) unless proxy
      proxy.start
      yield({ "ANTHROPIC_BASE_URL" => proxy.url })
    ensure
      proxy&.stop
    end

    def self.for_env(env, command)
      return nil unless env["CLAUDE_GO"] == "1"
      return nil unless command.to_s.empty?
      upstream = env["ANTHROPIC_BASE_URL"].to_s
      return nil if upstream.empty?
      uri = URI.parse(upstream)
      raise ArgumentError, "ANTHROPIC_BASE_URL must be an http or https URL" unless %w[http https].include?(uri.scheme) && uri.host
      new(uri)
    rescue URI::InvalidURIError
      raise ArgumentError, "ANTHROPIC_BASE_URL is not a valid URL"
    end
    private_class_method :for_env

    def initialize(upstream)
      @upstream = upstream
      @sockets = []
      @threads = []
      @mutex = Mutex.new
    end

    def start
      @server = TCPServer.new("127.0.0.1", 0)
      @port = @server.addr[1]
      @thread = Thread.new { accept_loop }
      @thread.report_on_exception = false
      self
    end

    def url = "http://127.0.0.1:#{@port}"

    def stop
      server, @server = @server, nil
      close_quietly(server)
      @mutex.synchronize { @sockets.dup }.each { |socket| close_quietly(socket) }
      @thread&.join(2)
      @mutex.synchronize { @threads.dup }.each { |thread| thread.join(2) }
    end

    private

    def accept_loop
      while (client = @server.accept)
        @mutex.synchronize { @threads << Thread.new(client) { |socket| serve(socket) }.tap { |thread| thread.report_on_exception = false } }
      end
    rescue IOError, Errno::EBADF
      nil
    end

    def serve(client)
      track(client)
      request_line = client.gets("\r\n")
      return unless request_line

      method, target, = request_line.split(" ", 3)
      return unless method && target

      headers = read_headers(client)
      body = read_body(client, headers)
      body = add_thinking(body) if method == "POST" && target.split("?", 2).first == MESSAGES_PATH
      relay(client, method, target, headers, body)
    rescue IOError, Errno::ECONNRESET, Errno::EPIPE, Errno::EBADF, ArgumentError
      nil
    ensure
      close_quietly(client)
    end

    def read_headers(client)
      headers = []
      while (line = client.gets("\r\n"))
        break if line == "\r\n" || line == "\n"
        name, value = line.split(":", 2)
        headers << [name.strip, value.to_s.strip] if name
      end
      headers
    end

    def read_body(client, headers)
      chunked = headers.any? { |name, value| name.casecmp?("transfer-encoding") && value.downcase.include?("chunked") }
      return read_chunked(client) if chunked
      length = headers.find { |name, _| name.casecmp?("content-length") }&.last
      client.read(length.to_s.to_i).to_s
    end

    def read_chunked(client)
      body = +""
      loop do
        size = client.gets("\r\n").to_s.split(";", 2).first.to_i(16)
        break if size.zero?
        body << client.read(size).to_s
        client.read(2)
      end
      while (line = client.gets("\r\n"))
        break if line == "\r\n" || line == "\n"
      end
      body
    end

    def add_thinking(body)
      parsed = JSON.parse(body)
      return body unless parsed.is_a?(Hash)
      parsed["thinking"] = { "type" => "disabled" }
      JSON.generate(parsed)
    rescue JSON::ParserError
      body
    end

    def relay(client, method, target, headers, body)
      begin
        socket = TCPSocket.new(@upstream.host, @upstream.port)
        track(socket)
        socket = wrap_ssl(socket) if @upstream.scheme == "https"
        socket.write(upstream_request(method, target, headers, body))
        socket.flush
      rescue SystemCallError, SocketError, OpenSSL::SSL::SSLError, IOError, ArgumentError
        respond_bad_gateway(client)
        return
      end
      pump(socket, client)
    rescue IOError, SystemCallError
      nil
    ensure
      close_quietly(socket)
    end

    def upstream_request(method, target, headers, body)
      base = @upstream.path.to_s.sub(%r{/\z}, "")
      lines = ["#{method} #{base}#{target} HTTP/1.1"]
      headers.each do |name, value|
        lines << "#{name}: #{value}" unless HOP_HEADERS.include?(name.downcase)
      end
      lines << "Host: #{@upstream.host}:#{@upstream.port}"
      lines << "Content-Length: #{body.bytesize}"
      lines << "Connection: close"
      [lines.join("\r\n"), "\r\n\r\n", body].join
    end

    def wrap_ssl(socket)
      context = OpenSSL::SSL::SSLContext.new
      context.set_params(verify_mode: OpenSSL::SSL::VERIFY_PEER)
      ssl = OpenSSL::SSL::SSLSocket.new(socket, context)
      ssl.hostname = @upstream.host
      ssl.sync_close = true
      ssl.connect
      track(ssl)
      ssl
    end

    def pump(source, destination)
      while (chunk = source.readpartial(65_536))
        destination.write(chunk)
        destination.flush
      end
    rescue EOFError
      nil
    end

    def respond_bad_gateway(client)
      text = '{"type":"error","error":{"type":"api_error","message":"upstream unreachable"}}'
      client.write("HTTP/1.1 502 Bad Gateway\r\nContent-Type: application/json\r\nContent-Length: #{text.bytesize}\r\nConnection: close\r\n\r\n#{text}")
    rescue IOError, SystemCallError
      nil
    end

    def track(socket) = @mutex.synchronize { @sockets << socket }
    def close_quietly(socket) = socket&.close rescue nil
  end
end
