require "json"

class StartingState < SpecMdWorld
  CHECK_COMMENTS = File.join(DOTFILES, "harness/tools/review/check-comments")
  REVIEW = File.join(DOTFILES, "harness/tools/review/review")
  REVIEW_PLAN = File.join(DOTFILES, "harness/tools/review/review-plan")
  MEASURE = File.join(DOTFILES, "harness/tools/review/samples/measure")
  ROLES = { "初見" => "first", "敵対的" => "adversarial", "確かめ" => "confirm", "結び付け" => "match", "計画" => "plan" }
  CRITERIA = "criteria:\n- name: 価値がある\n  items:\n  - role: 初見レビュー\n    text: 目的を満たしている\n  - role: 検査\n    text: 検査で見る項目\n- name: 変更しやすい\n  items:\n  - role: 敵対的レビュー\n    text: 責務が分かれている\n- name: 信用できる\n  items:\n  - role: 今ある reply の hook\n    text: hook で見る項目\n"
  PLAN = "title: 入力の直し\npurpose: 入力を直す\nscope:\n  - app/**\nspec:\n  - 空が弾かれる\ndesign:\n  - 既存に足す\n"
  EMPTY_FINDINGS = { findings: [] }.to_json
  NO_DECISIONS = { decisions: [] }.to_json
  NO_MATCHES = { matches: [] }.to_json
  ROLE_MARKERS = { "# 役: 初見レビュー" => "first", "# 役: 敵対的レビュー" => "adversarial", "# 役: 指摘の確かめ" => "confirm", "# 役: 結び付け" => "match", "# 役: 計画のレビュー" => "plan" }

  GO_ENV_KEYS = %w[ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_GO].freeze

  FAKE_CLAUDE_ENV = <<~'RUBY'
    require "json"
    prompt = STDIN.read
    bin = File.dirname(__FILE__)
    keys = %w[ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_GO].select { ENV.key?(it) }
    File.write(File.join(ENV.fetch("HOME"), "claude.env"), keys.empty? ? "none\n" : "#{keys.sort.join("\n")}\n")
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
    keys = %w[ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_GO].select { ENV.key?(it) }
    go = keys.empty? ? "none" : keys.sort.join(",")
    File.open(File.join(root, "ai", "calls.log"), "a") { |file| file.puts("#{role} findings=#{findings} diffs=#{diffs} small=#{small} go=#{go}") }
    timeouts = "review=#{ENV["REVIEW_AI_TIMEOUT_SECONDS"]} measure=#{ENV["MEASURE_AI_TIMEOUT_SECONDS"]}"
    File.open(File.join(root, "ai", "timeouts.log"), "a") { |file| file.puts("#{role} #{timeouts}") }
    IO.popen([File.join(bin, "fake-ai-real")], "r+") do |io|
      io.write(prompt)
      io.close_write
      print io.read
    end
    exit($?.exitstatus || 1)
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
    write("bin/claude", "#!#{RbConfig.ruby}\n#{FAKE_CLAUDE_ENV}", executable: true)
    ROLES.each_value { |role| write("ai/#{role}.json", { "confirm" => NO_DECISIONS, "match" => NO_MATCHES }.fetch(role, EMPTY_FINDINGS)) }
    state.grep(/\A(#{ROLES.keys.join("|")})  /) { |line| name, json = line.split(/\s{2,}/, 2); write("ai/#{ROLES.fetch(name)}.json", json.gsub("\\n", "\n")) }
    state.grep(/\A(失敗|遅い)  /) do |line|
      kind, name = line.split(/\s{2,}/, 2)
      @slow = true if kind == "遅い"
      write("ai/#{ROLES.fetch(name)}.#{kind == '失敗' ? 'fail' : 'slow'}", "boom")
    end
    state.grep(/\A環境  /) do |line|
      key, value = line.split(/\s{2,}/, 2).last.split("=", 2)
      @env_extra[key] = case value
      when "なし" then nil
      when "あり" then path("bin/fake-ai")
      else value
      end
    end
  end

  def command_folder = path("repo")

  def command_env
    seconds = @slow ? SHORT_SECONDS : LONG_SECONDS
    env = { "GATE_FILES" => nil, "REVIEW_AI" => path("bin/fake-ai"), "REVIEW_AI_TIMEOUT_SECONDS" => seconds, "MEASURE_AI" => path("bin/fake-ai"), "MEASURE_AI_TIMEOUT_SECONDS" => seconds }
    GO_ENV_KEYS.each { env[it] = nil }
    env.merge(@env_extra)
  end

  def steady(line) = line.gsub(root, "<場所>").gsub(/\d+\.\ds\b/, "<秒>")
end
