require "socket"

class StartingState < SpecMdWorld
  WT = File.join(DOTFILES, "harness/tools/wt/wt")
  HC_BG = File.join(DOTFILES, "harness/tools/wt/hc-bg/hc-bg")
  WT_ZSH = File.join(DOTFILES, "zsh/.zshrc.d/wt.zsh")
  ZSH_WT = "#!/bin/sh\nexec zsh -f -c \"compdef() {}; source #{WT_ZSH}; $1\"\n"
  HERDR_CALLS = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    file = File.join(__dir__, "herdr-app.calls")
    puts File.readlines(file).map { JSON.parse(it)["argv"] }.reject { it == ["ls"] }.map { it.join(" ") } if File.exist?(file)
  RUBY

  # 例: spec.md の 42310 は、実際には 42310 から空いている物を探して決めた番号（2つの作業フォルダで同時に流しても、ぶつからない）
  SHOWN_PORTS = [42100, 42101, 42102, 42103, 42104, 42310, 42311]

  def initialize(state)
    super()
    @ports = pick_ports
    @servers = []
    FileUtils.ln_s(WT, path("bin/wt"))
    FileUtils.ln_s(HC_BG, path("bin/hc-bg"))
    write("bin/zsh-wt", ZSH_WT, executable: true)
    write("bin/herdr-calls", HERDR_CALLS, executable: true)
    @main = git_repository("repo")
    state.grep(/\Aコミット済み/) { |line| write("repo/#{line.split.last}", "") }
    git(@main, "add", ".")
    git(@main, "commit", "-q", "--allow-empty", "-m", "first")
    state.grep(/\A未追跡/) { |line| write("repo/#{line.split.last}", "") }
    functions = state.grep(/\Aレシピ/).map { it.delete_prefix("レシピ").sub(/\A  /, "") }
    write("repo/.wt.sh", to_real(functions.join("\n") + "\n")) unless functions.empty?
    add_origin if state.any?(/\Aorigin/)
    spaces = state.grep(/\Aherdr の space/).map { it.split }.map { |_, _, _, id, folder, remote| { "id" => id, "folder" => path(folder), "machine" => (remote && "vps") } }
    fake_command("herdr-app", replies: { "ls" => JSON.generate("spaces" => spaces) }) unless spaces.empty?
    state.grep(/\A待ち受け中/) { |line| @servers << TCPServer.new("127.0.0.1", to_real(line)[/localhost:(\d+)/, 1].to_i) }
  end

  def cleanup
    @servers.each(&:close)
    super
  end

  # 理由: 打つコマンドは repo の中で動かし、herdr の外から始める（herdr の中の動きは、例で HC_TERMINAL_ID を付けて確かめる）
  def command_folder = path("repo")
  def command_env = { "HC_TERMINAL_ID" => nil }

  # 理由: 一時フォルダと git が出すコミットの番号は毎回変わるので、決まった印に置き換える
  def steady(line) = to_shown(line).gsub(root, "<場所>").gsub(/(?<=HEAD is now at |\(was )\h+/, "<hash>")
  def run(command, **) = super(command.map { to_real(it) }, **)

  private

  def pick_ports
    100.times do
      shift = rand(1..200) * 100
      mapping = SHOWN_PORTS.to_h { [it, it + shift] }
      return mapping if mapping.values.all? { port_free?(it) }
    end
    raise "空いているポートのかたまりが見つからない"
  end

  def port_free?(port)
    TCPServer.new("127.0.0.1", port).close
    true
  rescue SystemCallError
    false
  end

  def to_real(text) = text.gsub(/\b\d{5}\b/) { @ports.fetch(it.to_i, it) }
  def to_shown(text) = text.gsub(/\b\d{5}\b/) { @ports.key(it.to_i) || it }

  # 理由: origin は、main と同じ所から始まる、同じ一時フォルダの中の空のリポジトリにする
  def add_origin
    git(root, "init", "-q", "--bare", "-b", "main", path("origin.git"))
    git(@main, "remote", "add", "origin", path("origin.git"))
    git(@main, "push", "-q", "origin", "main")
    git(@main, "remote", "set-head", "origin", "main")
  end
end
