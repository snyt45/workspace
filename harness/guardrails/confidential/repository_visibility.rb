require "digest"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require_relative "../../tools/lib/repo"

module Confidential
  class RepositoryVisibility
    TTL_SECONDS = 600

    def initialize(root)
      @root = root
    end

    def call
      return "PRIVATE" unless remote?

      cached || ask_github
    rescue Errno::ENOENT, JSON::ParserError, Repo::Failed
      nil
    end

    private

    def remote? = !Repo.new(@root).git("remote").strip.empty?

    def cached
      JSON.parse(File.read(cache_file))["visibility"] if File.exist?(cache_file) && Time.now - File.mtime(cache_file) < TTL_SECONDS
    end

    def ask_github
      out, _, status = Open3.capture3("gh", "repo", "view", "--json", "visibility", chdir: @root)
      return nil unless status.success?

      JSON.parse(out)["visibility"].tap { save(it) }
    end

    def save(visibility)
      FileUtils.mkdir_p(File.dirname(cache_file))
      File.write(cache_file, JSON.generate("visibility" => visibility))
    end

    def cache_file = File.join(Dir.tmpdir, "confidential-scan", "visibility-#{Digest::SHA1.hexdigest(@root)}.json")
  end
end
