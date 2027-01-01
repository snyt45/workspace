require "open3"

module PortlessSwitch
  Cancelled = Class.new(StandardError)

  class Picker
    FZF_OPTIONS = ["--height=~50%", "--reverse", "--header-first", "--info=hidden", "--no-separator"]

    def initialize(name, worktrees, current_target)
      @name = name
      @worktrees = worktrees
      @current_target = current_target
    end

    def call
      choices = menu_lines
      line, status = Open3.capture2("fzf", *FZF_OPTIONS, "--prompt=#{@name}> ", "--header=#{header}", stdin_data: choices.keys.join("\n"))
      raise Cancelled unless status.success?
      choices.fetch(line.chomp)
    end

    private

    # 例: {"● b   http://b.api.localhost" => route, "  a   http://a.api.localhost" => route}
    def menu_lines
      current, others = @worktrees.partition { it.url == @current_target }
      name_width = @worktrees.map { it.worktree_name.size }.max
      url_width = @worktrees.map { it.url.size }.max
      (current + others).map do |route|
        mark = current.include?(route) ? "●" : " "
        ["#{mark} #{route.worktree_name.ljust(name_width)}   #{route.url.ljust(url_width)}".rstrip, route]
      end.to_h
    end

    def header
      lines = ["Point http://#{@name}.localhost at:"]
      lines << "(now: #{@current_target}, which is not listed)" if @current_target && @worktrees.none? { it.url == @current_target }
      lines.join("\n")
    end
  end
end
