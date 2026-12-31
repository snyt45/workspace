require_relative "label"
require_relative "screen"

class Gate::Progress
  PLANNING = "計画中"

  def initialize(screen = Gate::Screen.new, terminal: ENV["HC_TERMINAL_ID"].to_s)
    @screen = screen
    @terminal = terminal
    @shown = false
  end

  def during(text)
    show(text)
    yield
  ensure
    clear
  end

  def show(text)
    @shown = true
    @screen.progress(text)
    write_label(text)
  end

  def clear
    return unless @shown
    @shown = false
    write_label("")
  end

  def keep_planning
    @screen.progress(PLANNING)
    write_label(PLANNING)
  end

  def clear_planning
    write_label("") if label == PLANNING
  end

  private

  def label = Gate::Label.read(@terminal)
  def write_label(text) = Gate::Label.write(@terminal, text)
end

class Gate::CheckProgress
  BOTH = "テスト・レビュー中"
  TESTS = "テスト中"
  REVIEW = "レビュー中"

  def initialize(progress)
    @progress = progress
    @running = []
    @lock = Mutex.new
  end

  def start
    @lock.synchronize do
      @running = %i[tests review]
      @progress.show(message)
    end
  end

  def done(part)
    @lock.synchronize do
      return if @running.empty?
      @running.delete(part)
      @progress.show(message) unless @running.empty?
    end
  end

  def clear
    @lock.synchronize do
      @running.clear
      @progress.clear
    end
  end

  private

  def message
    return BOTH if @running.size == 2
    @running.include?(:tests) ? TESTS : REVIEW
  end
end
