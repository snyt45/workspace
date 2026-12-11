require_relative "sandbox"

class HerdrModsWorld
  HERDR_MODS = File.expand_path("../../herdr_mods.rb", __dir__)
  MOD_NAME = "sample-mod".freeze

  INSTALL_NEEDING_HERDR = <<~SH.freeze
    #!/bin/sh
    echo run >> "$RUNS_FILE"
    mkdir -p "$HERDR_APP_HOME/mods/own" && echo own > "$HERDR_APP_HOME/mods/own/main.js"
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
    @sandbox = Sandbox.new
    @sandbox.fake_command("bin/herdr-app", %([ -e "#{herdr_up_flag}" ]))
    @sandbox.fake_command("bin/open", %(touch "#{opened_flag}"; [ -z "$OPEN_STARTS_HERDR" ] || touch "#{herdr_up_flag}"))
    @repo = @sandbox.path("mods-repo")
    FileUtils.mkdir_p(@repo)
    @sandbox.git(@repo, "init", "-q", "-b", "main")
    @app = @sandbox.path("app")
  end

  def cleanup
    @sandbox.cleanup
  end

  def herdr_is_up
    FileUtils.touch(herdr_up_flag)
  end

  def install_into_the_default_app_home
    @app = @sandbox.path("home/.config/herdr-app")
  end

  def keys_json_in_dotfiles
    @sandbox.write("dotfiles/herdr-app/.config/herdr-app/keys.json", "keys\n")
  end

  def keys_json_is_a_link?
    File.symlink?(File.join(@app, "keys.json"))
  end

  def publish(install_script)
    @sandbox.write("mods-repo/install.sh", install_script, executable: true)
    @sandbox.git(@repo, "add", ".")
    @sandbox.git(@repo, "commit", "-q", "-m", "x")
    commit = @sandbox.git(@repo, "rev-parse", "HEAD")
    list(commit)
    commit
  end

  def list(commit)
    @sandbox.write("mods.txt", "# コメント\n\n#{MOD_NAME}  #{@repo}  #{commit}  ./install.sh\n")
  end

  def run(*args, open_starts_herdr: false)
    @sandbox.run([HERDR_MODS, *args], env: env(open_starts_herdr))
  end

  def installed?(part)
    File.exist?(File.join(@app, "mods", part, "main.js"))
  end

  def recorded_commit
    stamp = File.join(@app, ".herdr-mods", MOD_NAME)
    File.exist?(stamp) ? File.read(stamp).strip : nil
  end

  def install_runs
    File.exist?(runs_file) ? File.readlines(runs_file).size : 0
  end

  def herdr_was_opened?
    File.exist?(opened_flag)
  end

  private

  def env(open_starts_herdr)
    {
      "PATH" => "#{@sandbox.path('bin')}:#{ENV['PATH']}",
      "HOME" => @sandbox.path("home"),
      "DOTFILES_DIR" => @sandbox.path("dotfiles"),
      "XDG_STATE_HOME" => nil,
      "XDG_CACHE_HOME" => @sandbox.path("cache"),
      "HERDR_APP_HOME" => @app,
      "HERDR_MODS_LIST" => @sandbox.path("mods.txt"),
      "HERDR_WAIT_SECONDS" => "1",
      "RUNS_FILE" => runs_file,
      "OPEN_STARTS_HERDR" => open_starts_herdr ? "1" : nil,
    }
  end

  def runs_file
    @sandbox.path("runs")
  end

  def herdr_up_flag
    @sandbox.path("herdr-is-up")
  end

  def opened_flag
    @sandbox.path("opened")
  end
end
