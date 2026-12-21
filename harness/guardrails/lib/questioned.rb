require "fileutils"
require "json"
require "tmpdir"

class Questioned
  def initialize(hook_name, session_id)
    @hook_name = hook_name
    @session_id = session_id
  end

  def first_time(keys)
    fresh = keys.reject { already_questioned.include?(it) }
    return fresh if fresh.empty?

    save((already_questioned + fresh).uniq.sort)
    fresh
  end

  private

  def already_questioned
    @already_questioned ||= File.exist?(file) ? JSON.parse(File.read(file, encoding: "UTF-8")) : []
  end

  def save(keys)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, JSON.generate(keys))
  end

  def file = File.join(Dir.tmpdir, "claude-#{@hook_name}", "#{session}.json")

  def session = @session_id.to_s.empty? ? "no-session" : @session_id
end
