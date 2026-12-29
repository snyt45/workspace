require_relative "progress"

class Gate::CheckProgress
  BOTH = "テスト・レビュー中"
  TESTS = "テスト中"
  REVIEW = "レビュー中"

  def initialize(progress)
    @progress = progress
    @running = []
    @active = false
    @lock = Mutex.new
  end

  def start
    @lock.synchronize do
      @active = true
      @running = %i[tests review]
      @progress.show(message)
    end
  end

  def done(part)
    @lock.synchronize do
      return unless @active
      @running.delete(part)
      @progress.show(message) unless @running.empty?
    end
  end

  def clear
    @lock.synchronize do
      @active = false
      @progress.clear
    end
  end

  private

  def message
    return BOTH if @running.size == 2
    @running.include?(:tests) ? TESTS : REVIEW
  end
end
