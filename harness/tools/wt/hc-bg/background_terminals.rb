require "open3"
require_relative "../../lib/hc"
require_relative "failure"

module HcBg
  class BackgroundTerminals
    LABEL_KEY = "hc-bg"

    def initialize(cwd: Dir.pwd)
      @cwd = cwd
    end

    def start(name, command)
      run(name, command, cwd: @cwd, project: project_folder)
      name
    end

    def restart(name)
      terminal = newest_started_by_hc_bg(name)
      raise Failure, "nothing to restart: hc has no record of a terminal named #{name} that hc-bg started" unless terminal
      Hc.call("kill", terminal["address"]) if terminal["state"] == "live"
      run(name, terminal["argv"], cwd: terminal["cwd"], project: terminal["labels"][LABEL_KEY])
      name
    end

    def stop
      label = label_of(project_folder)
      listed("--json", "--label", label).each { Hc.call("kill", it["address"]) }
      listed("--all", "--json", "--label", label).each { Hc.call("rm", it["address"]) }
    end

    private

    def project_folder
      top, status = Open3.capture2("git", "rev-parse", "--show-toplevel", err: File::NULL)
      status.success? ? top.chomp : @cwd
    end

    def listed(*options) = Hc.json("ls", *options).fetch("terminals")

    def label_of(folder) = "#{LABEL_KEY}=#{folder}"

    def run(name, command, cwd:, project:)
      Hc.call("run", "--bg", "--json", "--no-parent", "--name", name, "--cwd", cwd, "--label", label_of(project), "--", *command)
    end

    def newest_started_by_hc_bg(name)
      named = listed("--all", "--json").select { it["name"] == name }
      # 理由: hc ls の要約にはコマンド（argv）と札（labels）が無いので、1つずつ hc get で読む
      details = named.map { Hc.json("get", it["address"]) }
      details.select { it["labels"].key?(LABEL_KEY) }.max_by { it["created_ms"] }
    end
  end
end
