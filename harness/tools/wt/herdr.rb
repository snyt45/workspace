require_relative "../lib/herdr_app"
require_relative "say"

module Wt
  # herdr の中（HC_TERMINAL_ID があり herdr-app が PATH にある）でだけ、space を開け閉めする
  module Herdr
    module_function

    def inside? = !ENV["HC_TERMINAL_ID"].to_s.empty? && ENV["PATH"].to_s.split(":").any? { File.executable?(File.join(it, "herdr-app")) }

    def open_space(name, folder)
      return unless inside?
      herdr("do", "space.new", "--name", name, "--folder", folder, "--focus", "false") ||
        Say.announce("could not open a herdr space")
    end

    def close_spaces_of(folder)
      return unless inside?
      HerdrApp.spaces.select { it["folder"] == folder && it["machine"].nil? }.each do |space|
        herdr("do", "space.close", "--id", space["id"], "--confirmed", "true") ||
          Say.announce("could not close the herdr space #{space['id']}")
      end
    rescue Failure
      Say.announce("could not list herdr spaces")
    end

    def herdr(*args) = system("herdr-app", *args, out: File::NULL)
  end
end
