require "json"
require "openssl"
require "socket"
require "uri"

class StartingState < SpecMdWorld
  CHECK_COMMENTS = File.join(DOTFILES, "harness/tools/review/check-comments")
  REVIEW = File.join(DOTFILES, "harness/tools/review/review")
  REVIEW_PLAN = File.join(DOTFILES, "harness/tools/review/review-plan")
  MEASURE = File.join(DOTFILES, "harness/tools/review/samples/measure")
  ROLES = { "初見" => "first", "敵対的" => "adversarial", "判定" => "judge", "確かめ" => "confirm", "結び付け" => "match", "計画" => "plan" }
  CRITERIA = "criteria:\n- name: 価値がある\n  items:\n  - role: 初見レビュー\n    text: 目的を満たしている\n  - role: 検査\n    text: 検査で見る項目\n- name: 変更しやすい\n  items:\n  - role: 敵対的レビュー\n    text: 責務が分かれている\n- name: 信用できる\n  items:\n  - role: 今ある reply の hook\n    text: hook で見る項目\ndecision: 説明\n"
  PLAN = "title: 入力の直し\npurpose: 入力を直す\nscope:\n  - app/**\nspec:\n  - 空が弾かれる\ndesign:\n  - 既存に足す\n"
  PASSING_JUDGE = { items: [{ criterion: "価値がある", item: "目的を満たしている", pass: true, evidence: { file: "app/a.rb", line: 1 } },
                            { criterion: "変更しやすい", item: "責務が分かれている", pass: true, evidence: { file: "app/a.rb", line: 1 } }] }.to_json
  EMPTY_FINDINGS = { findings: [] }.to_json
  NO_DECISIONS = { decisions: [] }.to_json
  NO_MATCHES = { matches: [] }.to_json
  ROLE_MARKERS = { "# 役: 初見レビュー" => "first", "# 役: 敵対的レビュー" => "adversarial", "# 役: 受け入れ判定" => "judge", "# 役: 指摘の確かめ" => "confirm", "# 役: 結び付け" => "match", "# 役: 計画のレビュー" => "plan" }

  FAKE_CLAUDE_WITH_UPSTREAM = <<~'RUBY'
    require "json"
    require "net/http"
    require "stringio"
    require "uri"
    prompt = STDIN.read
    bin = File.dirname(__FILE__)
    base = ENV["ANTHROPIC_BASE_URL"].to_s
    unless base.empty?
      original = ENV["ORIGINAL_BASE_URL"].to_s
      via = !original.empty? && base == original ? "direct" : "proxy"
      File.write(File.join(ENV.fetch("HOME"), "via"), via)
      File.write(File.join(ENV.fetch("HOME"), "proxy.port"), URI(base).port.to_s) if via == "proxy"
      uri = URI(base)
      path = ENV["FAKE_CLAUDE_PATH"] || "/v1/messages"
      payload = if path == "/v1/messages"
        ENV["FAKE_CLAUDE_BODY"] || JSON.generate("model" => "sonnet", "messages" => [{ "role" => "user", "content" => prompt }])
      else
        JSON.generate("messages" => [{ "role" => "user", "content" => "素通し" }])
      end
      headers = { "content-type" => "application/json", "Authorization" => "Bearer #{ENV["ANTHROPIC_AUTH_TOKEN"]}", "x-opencode-session" => "test-session" }
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      method = ENV["FAKE_CLAUDE_METHOD"] || "POST"
      if method == "GET"
        request = Net::HTTP::Get.new("#{uri.path}#{path}", headers)
      else
        klass = { "POST" => Net::HTTP::Post, "PUT" => Net::HTTP::Put }.fetch(method)
        request = klass.new("#{uri.path}#{path}", headers)
        if ENV["FAKE_CLAUDE_CHUNKED"]
          request.body_stream = StringIO.new(payload)
          request["Transfer-Encoding"] = "chunked"
        else
          request.body = payload
        end
      end
      response = http.request(request)
      File.write(File.join(ENV.fetch("HOME"), "upstream.code"), response.code)
      abort "upstream #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    end
    IO.popen([File.join(bin, "fake-ai")], "r+") do |io|
      io.write(prompt)
      io.close_write
      print io.read
    end
    exit($?.exitstatus || 1)
  RUBY

  FAKE_AI_WRAPPER = <<~'RUBY'
    require "json"
    prompt = STDIN.read
    bin = File.dirname(__FILE__)
    root = File.dirname(bin)
    roles = JSON.parse(File.read(File.join(bin, "fake-ai-real.roles")))
    text = prompt.dup.force_encoding("UTF-8").scrub
    role = roles.find { |marker, _| text.include?(marker) }&.last || "unknown"
    findings = text.scan(/"id":"F\d+"/).size
    diffs = text.scan(/^diff --git/).size
    small = text.include?("app/small.rb") ? "yes" : "no"
    base = ENV["ANTHROPIC_BASE_URL"].to_s
    via = base.empty? ? "none" : (base == ENV["ORIGINAL_BASE_URL"].to_s ? "direct" : "proxy")
    File.open(File.join(root, "ai", "calls.log"), "a") { |file| file.puts("#{role} findings=#{findings} diffs=#{diffs} small=#{small} via=#{via}") }
    timeouts = "review=#{ENV["REVIEW_AI_TIMEOUT_SECONDS"]} measure=#{ENV["MEASURE_AI_TIMEOUT_SECONDS"]}"
    File.open(File.join(root, "ai", "timeouts.log"), "a") { |file| file.puts("#{role} #{timeouts}") }
    IO.popen([File.join(bin, "fake-ai-real")], "r+") do |io|
      io.write(prompt)
      io.close_write
      print io.read
    end
    exit($?.exitstatus || 1)
  RUBY

  PORT_STATE = <<~'RUBY'
    require "socket"
    port = File.read(ARGV.first).to_i
    begin
      TCPSocket.new("127.0.0.1", port).close
      puts "open"
    rescue SystemCallError
      puts "closed"
    end
  RUBY

  SHORT_SECONDS = "1"
  LONG_SECONDS = "60"

  def initialize(state)
    super()
    @env_extra = {}
    @slow = false
    repo = git_repository("repo")
    state.grep(/\Aコミット済み/) { |line| _, file, text = line.split(/\s+/, 3); write("repo/#{file}", text.to_s.gsub("\\n", "\n")) }
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    FileUtils.ln_s(CHECK_COMMENTS, path("bin/check-comments"))
    FileUtils.ln_s(REVIEW, path("bin/review"))
    FileUtils.ln_s(REVIEW_PLAN, path("bin/review-plan"))
    FileUtils.ln_s(MEASURE, path("bin/measure"))
    write("criteria.yml", CRITERIA)
    write("plan.yml", PLAN)
    fake_claude("fake-ai", roles: ROLE_MARKERS)
    FileUtils.mv(path("bin/fake-ai"), path("bin/fake-ai-real"))
    FileUtils.mv(path("bin/fake-ai.roles"), path("bin/fake-ai-real.roles"))
    write("bin/fake-ai", "#!#{RbConfig.ruby}\n#{FAKE_AI_WRAPPER}", executable: true)
    write("bin/claude", "#!#{RbConfig.ruby}\n#{FAKE_CLAUDE_WITH_UPSTREAM}", executable: true)
    write("bin/port-state", "#!#{RbConfig.ruby}\n#{PORT_STATE}", executable: true)
    ROLES.each_value { |role| write("ai/#{role}.json", { "judge" => PASSING_JUDGE, "confirm" => NO_DECISIONS, "match" => NO_MATCHES }.fetch(role, EMPTY_FINDINGS)) }
    state.grep(/\A(#{ROLES.keys.join("|")})  /) { |line| name, json = line.split(/\s{2,}/, 2); write("ai/#{ROLES.fetch(name)}.json", json.gsub("\\n", "\n")) }
    state.grep(/\A(失敗|遅い)  /) do |line|
      kind, name = line.split(/\s{2,}/, 2)
      @slow = true if kind == "遅い"
      write("ai/#{ROLES.fetch(name)}.#{kind == '失敗' ? 'fail' : 'slow'}", "boom")
    end
    state.grep(/\A上流なし\s*\z/) { @upstream_unreachable = true }
    state.grep(/\A上流(?<tls>  TLS)?\s*\z/) { |line| start_upstream(tls: line.include?("TLS")) }
    state.grep(/\A素通し\s*\z/) { @env_extra["FAKE_CLAUDE_PATH"] = "/v1/other" }
    state.grep(/\A環境  /) do |line|
      key, value = line.split(/\s{2,}/, 2).last.split("=", 2)
      @env_extra[key] = case value
      when "なし" then nil
      when "あり" then path("bin/fake-ai")
      else value
      end
    end
  end

  def cleanup
    begin
      @upstream_server&.close
    rescue IOError
      nil
    end
    @upstream_thread&.join(1)
    super
  end

  def command_folder = path("repo")

  def command_env
    seconds = @slow ? SHORT_SECONDS : LONG_SECONDS
    env = { "GATE_FILES" => nil, "REVIEW_AI" => path("bin/fake-ai"), "REVIEW_AI_TIMEOUT_SECONDS" => seconds, "MEASURE_AI" => path("bin/fake-ai"), "MEASURE_AI_TIMEOUT_SECONDS" => seconds,
            "CLAUDE_GO" => nil, "ANTHROPIC_BASE_URL" => nil, "ANTHROPIC_AUTH_TOKEN" => nil, "ORIGINAL_BASE_URL" => nil, "SSL_CERT_FILE" => nil }
    if @upstream_port
      env["ANTHROPIC_BASE_URL"] = "#{@upstream_scheme}://127.0.0.1:#{@upstream_port}"
      env["ANTHROPIC_AUTH_TOKEN"] = "test-token"
      env["ORIGINAL_BASE_URL"] = env["ANTHROPIC_BASE_URL"]
      env["SSL_CERT_FILE"] = @upstream_cert if @upstream_cert
    elsif @upstream_unreachable
      env["ANTHROPIC_BASE_URL"] = "http://127.0.0.1:1"
      env["ANTHROPIC_AUTH_TOKEN"] = "test-token"
      env["ORIGINAL_BASE_URL"] = env["ANTHROPIC_BASE_URL"]
    end
    merged = env.merge(@env_extra)
    merged["ORIGINAL_BASE_URL"] ||= merged["ANTHROPIC_BASE_URL"] if merged["ANTHROPIC_BASE_URL"]
    merged
  end

  def steady(line) = line.gsub(root, "<場所>").gsub(/\d+\.\ds\b/, "<秒>")

  private

  def start_upstream(tls: false)
    @upstream_log = File.join(ENV.fetch("HOME"), "upstream.log")
    File.write(@upstream_log, "")
    server = TCPServer.new("127.0.0.1", 0)
    @upstream_port = server.addr[1]
    @upstream_scheme = tls ? "https" : "http"
    if tls
      key = OpenSSL::PKey::RSA.new(2048)
      cert = upstream_certificate(key)
      @upstream_cert = path("upstream-cert.pem")
      File.write(@upstream_cert, cert.to_pem)
      context = OpenSSL::SSL::SSLContext.new
      context.cert = cert
      context.key = key
      server = OpenSSL::SSL::SSLServer.new(server, context)
    end
    @upstream_server = server
    @upstream_thread = Thread.new { upstream_loop }
    @upstream_thread.report_on_exception = false
  end

  def upstream_certificate(key)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=127.0.0.1")
    cert.public_key = key.public_key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    factory = OpenSSL::X509::ExtensionFactory.new
    factory.subject_certificate = cert
    factory.issuer_certificate = cert
    cert.add_extension(factory.create_extension("basicConstraints", "CA:TRUE", true))
    cert.add_extension(factory.create_extension("subjectAltName", "IP:127.0.0.1"))
    cert.add_extension(factory.create_extension("keyUsage", "digitalSignature,keyEncipherment", true))
    cert.sign(key, OpenSSL::Digest::SHA256.new)
    cert
  end

  def upstream_loop
    while (client = @upstream_server.accept)
      handle_upstream(client)
    end
  rescue IOError, Errno::EBADF
    nil
  end

  def handle_upstream(client)
    request_line = client.gets("\r\n")
    method, target, = request_line.split(" ", 3)
    headers = {}
    while (line = client.gets("\r\n")) && line != "\r\n"
      name, value = line.split(":", 2)
      headers[name.to_s.downcase] = value.to_s.strip if name
    end
    body = client.read(headers["content-length"].to_i).to_s
    authorization = headers.key?("authorization") ? "yes" : "no"
    session = headers.key?("x-opencode-session") ? "yes" : "no"
    path = target.split("?", 2).first
    parsed = path == "/v1/messages" ? (JSON.parse(body) rescue nil) : nil
    line = if path == "/v1/messages" && parsed.is_a?(Hash)
      "#{method} #{target} thinking=#{parsed.dig("thinking", "type") || "none"} authorization=#{authorization} x-opencode-session=#{session}"
    else
      "#{method} #{target} body=#{body} authorization=#{authorization} x-opencode-session=#{session}"
    end
    File.open(@upstream_log, "a") { |file| file.puts(line) }
    reply = JSON.generate("thinking" => parsed.is_a?(Hash) ? parsed.dig("thinking", "type") : nil, "authorization" => authorization)
    client.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{reply.bytesize}\r\nConnection: close\r\n\r\n#{reply}")
  rescue IOError, Errno::ECONNRESET, Errno::EPIPE, NoMethodError
    nil
  ensure
    begin
      client&.close
    rescue IOError
      nil
    end
  end
end
