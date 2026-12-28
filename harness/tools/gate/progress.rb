class Gate::Progress
  BOTH = "テスト・レビュー中"
  TESTS = "テスト中"
  REVIEW = "レビュー中"

  def initialize(screen, terminal: ENV["HC_TERMINAL_ID"].to_s)
    @screen = screen
    @terminal = terminal
    @running = []
    @active = false
    @lock = Mutex.new
  end

  def start
    @lock.synchronize do
      @active = true
      @running = %i[tests review]
      show
    end
  end

  def done(part)
    @lock.synchronize do
      return unless @active
      @running.delete(part)
      show unless @running.empty?
    end
  end

  def clear
    @lock.synchronize do
      return unless @active
      @active = false
      write_label("gate=")
    end
  end

  private

  def show
    text = message
    @screen.progress(text)
    write_label("gate=#{text}")
  end

  def message
    return BOTH if @running.size == 2
    @running.include?(:tests) ? TESTS : REVIEW
  end

  def write_label(value)
    return if @terminal.empty?
    system("hc", "label", @terminal, value, out: File::NULL, err: File::NULL)
  rescue SystemCallError
    false
  end
end
