require_relative "sandbox"

class HerdrModsSandbox < Sandbox
  HERDR_MODS = File.expand_path("../../herdr_mods.rb", __dir__)
  MOD_NAME = "sample-mod".freeze

  INSTALL_NEEDING_HERDR = <<~SH.freeze
    #!/bin/sh
    mkdir -p "$HERDR_APP_HOME/mods/own" && echo own > "$HERDR_APP_HOME/mods/own/main.js"
    echo run >> "$HERDR_APP_HOME/install-runs"
    herdr-app status > /dev/null 2>&1 || { echo "open the Herdr app first" >&2; exit 1; }
    mkdir -p "$HERDR_APP_HOME/mods/nvim" && echo nvim > "$HERDR_APP_HOME/mods/nvim/main.js"
  SH

  INSTALL_REPLACING_KEYS_LINK = <<~SH.freeze
    #!/bin/sh
    mkdir -p "$HERDR_APP_HOME"
    echo keys > "$HERDR_APP_HOME/keys.json"
  SH

  BROKEN_INSTALL = "#!/bin/sh\necho broken >&2\nexit 1\n".freeze

  def initialize
    super
    fake_command("herdr-app", then_ruby: %(exit 1 unless File.exist?("#{path('herdr-is-up')}")))
    fake_command("open", then_ruby: %(File.write("#{path('herdr-is-up')}", "") if File.exist?("#{path('open-starts-herdr')}")))
    @repo = git_repository("mods-repo")
    @app = path("app")
  end

  def herdr_is_up
    write("herdr-is-up", "")
  end

  def install_into_the_default_app_home
    @app = path("home/.config/herdr-app")
  end

  def keys_json_in_dotfiles
    write("dotfiles/herdr-app/.config/herdr-app/keys.json", "keys\n")
  end

  def keys_json_is_a_link?
    File.symlink?(File.join(@app, "keys.json"))
  end

  def publish(install_script)
    write("mods-repo/install.sh", install_script, executable: true)
    git(@repo, "add", ".")
    git(@repo, "commit", "-q", "-m", "x")
    commit = git(@repo, "rev-parse", "HEAD")
    list(commit)
    commit
  end

  def list(commit)
    write("mods.txt", "# コメント\n\n#{MOD_NAME}  #{@repo}  #{commit}  ./install.sh\n")
  end

  def run_herdr_mods(*args, open_starts_herdr: false)
    write("open-starts-herdr", "") if open_starts_herdr
    run([HERDR_MODS, *args], env: {
      "HOME" => path("home"),
      "DOTFILES_DIR" => path("dotfiles"),
      "XDG_STATE_HOME" => nil,
      "XDG_CACHE_HOME" => path("cache"),
      "HERDR_APP_HOME" => @app,
      "HERDR_MODS_LIST" => path("mods.txt"),
      "HERDR_WAIT_SECONDS" => "1",
    })
  end

  def installed?(part)
    File.exist?(File.join(@app, "mods", part, "main.js"))
  end

  def recorded_commit
    stamp = File.join(@app, ".herdr-mods", MOD_NAME)
    File.exist?(stamp) ? File.read(stamp).strip : nil
  end

  def install_runs
    runs = File.join(@app, "install-runs")
    File.exist?(runs) ? File.readlines(runs).size : 0
  end

  def herdr_was_opened?
    !calls("open").empty?
  end
end
