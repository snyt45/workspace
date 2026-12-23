module Progress
  def self.skip(what, reason)
    warn "progress: skipped #{what}: #{reason.to_s.lines.first.to_s.strip}"
  end
end
