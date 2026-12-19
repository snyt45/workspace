class StartingState < SpecMdWorld
  CHECK_COMMENTS = File.join(DOTFILES, "harness/tools/review/check-comments")

  def initialize(state)
    super()
    repo = git_repository("repo")
    state.grep(/\Aコミット済み/) { |line| _, file, text = line.split(/\s+/, 3); write("repo/#{file}", text.to_s.gsub("\\n", "\n")) }
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    FileUtils.ln_s(CHECK_COMMENTS, path("bin/check-comments"))
  end

  def command_folder = path("repo")
  def command_env = { "GATE_FILES" => nil }
end
