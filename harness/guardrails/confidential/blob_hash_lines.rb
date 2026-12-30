require_relative "../../tools/lib/repo"

module Confidential
  class BlobHashLines
    FILE = "app/permissions/touched_tables.yml".freeze
    SECTION = "files:".freeze
    PLACE = /\t(?<commit>\h{40}):(?<file>.+):[^:]+:(?<line>\d+)\z/
    ENTRY = /\A +(?<path>\S.*): (?<hash>\h{40})\z/

    def initialize(root)
      @root = root
      @lines = {}
      @hashes = {}
    end

    def include?(finding)
      place = PLACE.match(finding.key)
      return false unless finding.kind == "secret" && place && place[:file] == FILE

      hash_line?(place[:commit], place[:line].to_i)
    rescue Repo::Failed
      false
    end

    private

    def hash_line?(commit, number)
      entry = ENTRY.match(lines(commit)[number - 1].to_s)
      !entry.nil? && in_section?(commit, number) && hashes(commit)[entry[:path]] == entry[:hash]
    end

    def in_section?(commit, number) = lines(commit).first(number - 1).reverse.find { it.match?(/\A\S/) } == SECTION

    def lines(commit) = @lines[commit] ||= repo.git("show", "#{commit}:#{FILE}").lines(chomp: true)

    def hashes(commit)
      @hashes[commit] ||= repo.git("ls-tree", "-r", "-z", commit).split("\0").to_h do |row|
        info, path = row.split("\t", 2)
        [path, info.split.last]
      end
    end

    def repo = @repo ||= Repo.new(@root)
  end
end
