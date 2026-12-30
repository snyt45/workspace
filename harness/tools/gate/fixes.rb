require_relative "failed"

class Gate::Fixes
  HASH = /\A[0-9a-f]{4,40}\z/i

  def initialize(repo) = @repo = repo

  def resolve(plan)
    names = plan.fixes
    full = names.map { |name| full_hash(name) }
    missing = names.zip(full).reject { |_, hash| hash }.map(&:first)
    raise Gate::Failed, "fixes: no commit #{missing.join(', ')}" unless missing.empty?
    full.uniq
  end

  private

  def full_hash(name)
    return nil unless HASH.match?(name)
    @repo.try("rev-parse", "--verify", "--quiet", "#{name.downcase}^{commit}")
  end
end
