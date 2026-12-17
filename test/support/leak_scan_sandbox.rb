require "fileutils"
require_relative "sandbox"

class LeakScanSandbox < Sandbox
  SCAN = File.join(DOTFILES, "bin/bin/leak-scan")
  INTERNAL_WORD = "社内コード名ゼウス"

  attr_reader :repo

  def initialize
    super
    FileUtils.ln_s(SCAN, path("bin/leak-scan"))
    @repo = git_repository("repo")
  end

  def stage(file, text)
    write("repo/#{file}", text)
    git(repo, "add", file)
  end

  def commit(file, text)
    stage(file, text)
    git(repo, "commit", "-q", "-m", "x")
  end

  def internal_words(text) = write("words", text)
  def visibility(value) = fake_command("gh", replies: { "repo view" => %({"visibility":"#{value}"}) })
  def gh_unknown = fake_command("gh", exit_code: 1)

  def scan_env(without_gitleaks: false)
    env = { "TMPDIR" => root, "LEAK_SCAN_WORDS" => path("words") }
    env.merge!("HOME" => root, "PATH" => "#{path('bin')}:/usr/bin:/bin") if without_gitleaks
    env
  end

  def scan(*args, cwd: repo, without_gitleaks: false) = run([SCAN, *args], chdir: cwd, env: scan_env(without_gitleaks:))
  def findings(result) = result.stdout.lines.map { JSON.parse(it) }
end
