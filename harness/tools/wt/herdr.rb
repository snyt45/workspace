require "json"
require "open3"
require_relative "failure"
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
      listing, status = Open3.capture2("herdr-app", "ls")
      spaces = JSON.parse(listing)&.fetch("spaces") if status.success?
      return Say.announce("could not list herdr spaces") unless spaces
      spaces.select { it["folder"] == folder && it["machine"].nil? }.each do |space|
        herdr("do", "space.close", "--id", space["id"], "--confirmed", "true") ||
          Say.announce("could not close the herdr space #{space['id']}")
      end
    end

    def herdr(*args) = system("herdr-app", *args, out: File::NULL)
  end
end
