require_relative "sandbox"

class HerdrModsWorld
  HERDR_MODS = File.expand_path("../../herdr_mods.rb", __dir__)

  INSTALL_NEEDING_HERDR = <<~SH.freeze
    #!/bin/sh
    mkdir -p "$HERDR_APP_HOME"
    echo run >> "#{'$'}{RUNS_FILE}"
    mkdir -p "$HERDR_APP_HOME/mods/own" && echo own > "$HERDR_APP_HOME/mods/own/main.js"
    herdr-app status > /dev/null 2>&1 || { echo "open the Herdr app first" >&2; exit 1; }
    mkdir -p "$HERDR_APP_HOME/mods/nvim" && echo nvim > "$HERDR_APP_HOME/mods/nvim/main.js"
  SH

  BROKEN_INSTALL = "#!/bin/sh\necho broken >&2\nexit 1\n".freeze

  def initialize
    @sandbox = Sandbox.new
    @sandbox.fake_command("bin/herdr-app", %([ -e "#{herdr_up_flag}" ]))
    @sandbox.fake_command("bin/open", %(touch "#{@sandbox.path('opened')}"; [ -z "$OPEN_STARTS_HERDR" ] || touch "#{herdr_up_flag}"))
    @repo = @sandbox.path("mods-repo")
    FileUtils.mkdir_p(@repo)
    @sandbox.git(@repo, "init", "-q", "-b", "main")
    @app = @sandbox.path("app")
  end

  def cleanup
    @sandbox.cleanup
  end

def install_into_the_default_app_home
  @app = @sandbox.path("home/.config/herdr-app")
end

def dotfiles_file(relative)
  @sandbox.write("dotfiles/pkg/#{relative}", "x")
end

def home_has_link?(relative)
  File.symlink?(@sandbox.path("home", relative))
end

  def herdr_is_up
    FileUtils.touch(herdr_up_flag)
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
    @sandbox.write("mods.txt", "# コメント\n\nfake  #{@repo}  #{commit}  ./install.sh\n")
  end

  def run(*args, open_starts_herdr: false)
    env = {
      "PATH" => "#{@sandbox.path('bin')}:#{ENV['PATH']}",
      "HOME" => @sandbox.path("home"),
      "DOTFILES_DIR" => @sandbox.path("dotfiles"),
      "XDG_STATE_HOME" => nil,
      "HERDR_APP_HOME" => @app,
      "XDG_CACHE_HOME" => @sandbox.path("cache"),
      "HERDR_MODS_LIST" => @sandbox.path("mods.txt"),
      "HERDR_WAIT_SECONDS" => "1",
      "RUNS_FILE" => @sandbox.path("runs"),
      "OPEN_STARTS_HERDR" => open_starts_herdr ? "1" : nil,
    }
    @sandbox.run([HERDR_MODS, *args], env: env)
  end

  def installed?(part)
    File.exist?(File.join(@app, "mods", part, "main.js"))
  end

  def recorded_commit
    stamp = File.join(@app, ".herdr-mods", "fake")
    File.exist?(stamp) ? File.read(stamp).strip : nil
  end

  def install_runs
    runs = @sandbox.path("runs")
    File.exist?(runs) ? File.readlines(runs).size : 0
  end

  def herdr_was_opened?
    File.exist?(@sandbox.path("opened"))
  end

  private

  def herdr_up_flag
    @sandbox.path("herdr-is-up")
  end
end
