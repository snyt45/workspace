module WorktreeList
  Entry = Data.define(:path, :branch)

  def self.parse(porcelain)
    porcelain.split("\n\n").map { Entry.new(it[/^worktree (.*)$/, 1], it[%r{^branch refs/heads/(.*)$}, 1]) }
  end
end
