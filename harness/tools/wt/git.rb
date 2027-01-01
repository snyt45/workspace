require "open3"
require_relative "../lib/failure"

module Wt
  module Git
    module_function

    def output(folder, *args)
      output, status = Open3.capture2("git", "-C", folder, *args, err: File::NULL)
      status.success? ? output.chomp : nil
    end

    def run(folder, *args)
      system("git", "-C", folder, *args, out: :err) || raise(Failure, "git #{args.join(' ')} failed")
    end
  end
end
