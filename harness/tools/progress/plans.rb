require_relative "../lib/plan"
require_relative "skip"

module Progress
  class Plans
    def initialize(folder)
      @folder = folder
    end

    def read(what)
      plan = Plan.read(yield)
      return plan unless plan.missing.include?("yaml")
      Progress.skip(what, "unreadable YAML")
    rescue StandardError => e
      Progress.skip(what, e.message)
    end

    def number_in(file)
      File.basename(file.to_s).sub(/\.ya?ml\z/i, "")[/\A[A-Za-z0-9]+-[A-Za-z0-9]+/]
    end

    def number_titled(title)
      file = files_by_title[title]
      file && number_in(file)
    end

    private

    def files_by_title
      @files_by_title ||= files.each_with_object({}) do |file, found|
        title = read(file) { File.read(file, encoding: "UTF-8") }&.title
        found[title] ||= File.basename(file) unless title.to_s.empty?
      end
    end

    def files
      return [] unless @folder && File.directory?(@folder)
      Dir.glob(File.join(@folder, "*.{yml,yaml}")).sort
    end
  end
end
