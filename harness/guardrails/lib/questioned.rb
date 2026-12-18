require "fileutils"
require "json"
require "tmpdir"

module Questioned
  module_function

  def first_time(hook_name, session_id, keys)
    session = session_id.to_s.empty? ? "no-session" : session_id
    file = File.join(Dir.tmpdir, "claude-#{hook_name}", "#{session}.json")
    questioned = File.exist?(file) ? JSON.parse(File.read(file, encoding: "UTF-8")) : []
    fresh = keys.reject { questioned.include?(it) }
    return fresh if fresh.empty?
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, JSON.generate((questioned + fresh).uniq.sort))
    fresh
  end
end
