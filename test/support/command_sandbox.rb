require "fileutils"
require_relative "sandbox"

class CommandSandbox < Sandbox
  HOOK = File.join(DOTFILES, "harness/guardrails/command/hook")
  WORD = "example-production-cluster"
  STOPPED = 2
  PASSED = 0

  def initialize
    super
    FileUtils.cp(HOOK, path("hook"))
    words_file_says("# 見本\n\n#{WORD}\n")
  end

  def words_file_says(words)
    words ? write("production-words", words) : FileUtils.rm_f(path("production-words"))
  end

  def guard(command) = run_ruby(path("hook"), input: { "tool_input" => { "command" => command } }.to_json)
end
