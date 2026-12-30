require_relative "support"

module HarnessTrend
  class Conversations
    TRACKED = %w[lead worker].freeze
    Result = Data.define(:tokens, :gate_starts, :errors)
    def initialize(periods, projects_dir: File.join(Dir.home, ".claude/projects"))
      @projects_dir, @errors = projects_dir, []
      @days = periods.flat_map { |period| period.day_list.map(&:to_s) }.to_h { |day| [day, true] }
      day = periods.map(&:from_day).min
      @start = Time.new(day.year, day.month, day.day, 0, 0, 0, Period::JST) - Rules::GATE_START_WINDOW
    end
    def call
      scan = { tokens: {}, gate_starts: [], errors: [] }
      roles = {}
      transcript_files.each { |file| scan_file(file, scan, roles) if File.file?(file) }
      Result.new(tokens: scan[:tokens], gate_starts: scan[:gate_starts], errors: (@errors + scan[:errors]).uniq)
    end
    private

    def transcript_files
      unless Dir.exist?(@projects_dir)
        @errors << @projects_dir
        return []
      end
      Dir.glob(File.join(@projects_dir, "**", "*.jsonl")).select do |file|
        File.mtime(file) >= @start
      rescue SystemCallError
        @errors << file
        false
      end
    rescue SystemCallError
      @errors << @projects_dir
      []
    end
    def scan_file(file, result, roles)
      return unless TRACKED.include?(role_of_file(file, roles))
      sub = file.include?("/subagents/")
      state = { repo: repo_from_path(file), cwd: nil, seen: {} }
      File.foreach(file) do |line|
        read_tokens(line, state, result) if line.include?('"usage"')
        read_cwd(line, state) if state[:cwd].nil? && line.include?('"cwd"')
        read_gate_start(line, result) if !sub && line.include?("gate start") && line.include?('"tool_use"')
      end
    rescue SystemCallError, IOError
      result[:errors] << file
    end
    def role_of_file(file, cache)
      path = file.include?("/subagents/") ? file[%r{\A(.+)/subagents/}, 1] + ".jsonl" : file
      cache[path] ||= begin
        text = first_user_text(path).to_s
        text.include?("<command-name>/lead</command-name>") ? "lead" : text.lstrip.start_with?("あなたは作業者です") ? "worker" : "other"
      end
    end
    def first_user_text(file)
      File.foreach(file) do |line|
        next unless line.include?('"type":"user"')
        data = Json.parse(line)
        next unless data && data["type"] == "user" && !data["isSidechain"]
        text = content_text(data.dig("message", "content"))
        return text unless text.strip.empty?
      end
      nil
    end
    def content_text(content)
      return content if content.is_a?(String)
      Array(content).map { |part| part.is_a?(Hash) ? (part["text"].is_a?(String) ? part["text"] : part["content"].to_s) : "" }.join
    end
    def read_tokens(line, state, result)
      data = Json.parse(line)
      return unless data && data["type"] == "assistant" && (message = data["message"]) && (usage = message["usage"])
      numbers = %w[input_tokens output_tokens cache_read_input_tokens cache_creation_input_tokens].map { |key| usage[key].to_i }
      return if numbers.sum.zero?
      id = message["id"] || data["uuid"]
      return if state[:seen][id]
      state[:seen][id] = true
      time = Json.time(data["timestamp"])
      return unless time && @days[day = Json.day(time)]
      current = result[:tokens][[day, state[:repo]]] ||= [0, 0, 0, 0]
      numbers.each_with_index { |number, index| current[index] += number }
    end
    def read_cwd(line, state)
      data = Json.parse(line)
      return unless data.is_a?(Hash) && data["cwd"].is_a?(String)
      state[:cwd] = data["cwd"]
      state[:repo] = repo_from_path(state[:cwd]) if state[:repo] == "other"
    end
    def read_gate_start(line, result)
      data = Json.parse(line)
      return unless data && data["type"] == "assistant" && (content = data.dig("message", "content")).is_a?(Array)
      time = Json.time(data["timestamp"])
      return unless time
      content.each do |part|
        next unless part["type"] == "tool_use" && part["name"] == "Bash"
        command = part.dig("input", "command").to_s
        result[:gate_starts] << [time.to_f, command] if command.include?("gate start")
      end
    end
    def repo_from_path(path) = Repos::ALL.find { |name| path.include?(name) } || "other"
  end
end
