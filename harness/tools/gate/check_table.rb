class Gate
  class CheckTable
    Entry = Struct.new(:name, :command)

    attr_reader :common, :dotgate

    def initialize(dotgate:, common: "", harness: nil)
      @common = common
      @dotgate = dotgate.to_s
      @harness = harness
    end

    def merge_steps = steps("merge")
    def cleanup_steps = steps("cleanup")

    def old_review_line? = @dotgate.lines.any? { it.strip.match?(/\A@review\b/) }

    def entries(paths)
      shared = commands(@common, paths).map { Entry.new(it, File.join(@harness, it)) }
      (shared + commands(@dotgate, paths).map { Entry.new(it, it) }).uniq(&:name)
    end

    private

    def steps(kind) = @dotgate.lines.filter_map { it.strip[/\A@#{kind}\s+(.+)/, 1] }

    def commands(text, paths)
      text.lines(chomp: true).map(&:strip).reject { it.empty? || it.start_with?("#", "@") }.filter_map do |line|
        glob, command = line.split(/\s+/, 2)
        command if command && paths.any? { Plan.matches?(glob, it) }
      end.uniq
    end
  end
end
