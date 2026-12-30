module Commit
  module CommitLines
    COMMITS_SHOWN = 10

    def commit_lines(commits)
      hidden = commits.drop(COMMITS_SHOWN).size
      commits.first(COMMITS_SHOWN).map { "- #{it}" } + (hidden.zero? ? [] : ["and #{hidden} more"])
    end
  end
end
