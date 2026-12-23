module ReadBeforeWrite
  class Transcript
    def initialize(path) = @path = path

    def read_items(required)
      return required.map(&:name) unless @path.is_a?(String) && File.file?(@path)
      content = File.binread(@path)
      return [] unless content.include?("name")
      found = []
      content.each_line(chomp: true) do |line|
        required.each do |need|
          next unless line.include?(need.name)
          found << need.name if trace?(line, need) && !found.include?(need.name)
        end
        break if required.all? { |need| found.include?(need.name) }
      end
      found
    rescue SystemCallError
      required.map(&:name)
    end

    private

    def trace?(line, need)
      line.include?("<command-name>/#{need.name}</command-name>") ||
        (line.match?(/"name"\s*:\s*"Skill"/) && line.match?(%r{"skill"\s*:\s*"/?#{Regexp.escape(need.name)}"})) ||
        (line.match?(/"name"\s*:\s*"Read"/) && line.include?(read_suffix(need.file)))
    end

    def read_suffix(file)
      file.split("/").last(2).join("/")
    end
  end
end
