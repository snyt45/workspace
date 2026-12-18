require_relative "sandbox"

class HerdrModsSandbox < Sandbox
  HERDR_MODS = File.join(DOTFILES, "scripts/herdr_mods.rb")
  MOD_NAME = "sample-mod"

  INSTALL = <<~SH
    #!/bin/sh
    mkdir -p "$HERDR_APP_HOME/mods/own" && echo own > "$HERDR_APP_HOME/mods/own/main.js"
    echo run >> "$HERDR_APP_HOME/install-runs"
  SH

  BROKEN_INSTALL = "#!/bin/sh\necho broken >&2\nexit 1\n"

  def initialize
    super
    @repo = git_repository("mods-repo")
    @app = path("app")
  end

  def publish(install_script)
    write("mods-repo/install.sh", install_script, executable: true)
    git(@repo, "add", ".")
    git(@repo, "commit", "-q", "-m", "x")
    commit = git(@repo, "rev-parse", "HEAD")
    list(commit)
    commit
  end

  def list(commit) = write("mods.txt", "# コメント\n\n#{MOD_NAME}  #{@repo}  #{commit}  ./install.sh\n")

  def run_herdr_mods(*args)
    run([HERDR_MODS, *args], env: {
      "HOME" => path("home"),
      "XDG_CACHE_HOME" => path("cache"),
      "HERDR_APP_HOME" => @app,
      "HERDR_MODS_LIST" => path("mods.txt"),
    })
  end

  def installed? = File.exist?(File.join(@app, "mods", "own", "main.js"))

  def recorded_commit
    stamp = File.join(@app, ".herdr-mods", MOD_NAME)
    File.exist?(stamp) ? File.read(stamp).strip : nil
  end

  def install_runs
    runs = File.join(@app, "install-runs")
    File.exist?(runs) ? File.readlines(runs).size : 0
  end
end
