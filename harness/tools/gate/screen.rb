class Gate::Screen
  LABEL_WIDTH = 9
  TIME_COLUMN = 56

  def initialize(io = $stderr)
    @io = io
    @started = clock
    @label = nil
    @lock = Mutex.new
  end

  def rows(label, *texts, passed: true)
    texts.each { row(label, it) }
    passed
  end

  def failed(label, problem, *rest) = rows(label, "✗ #{problem}", *rest, passed: false)

  def check(name)
    started = clock
    problems, notes = yield
    row("checks", with_time("#{problems.empty? ? '✓' : '✗'} #{name}", TIME_COLUMN - 1, started))
    rows("checks", *[*notes, *problems].map { "    #{it}" }, passed: problems.empty?)
  end

  def reused(name) = rows("checks", "✓ #{name} · reused the last pass, not run")
  def progress(text) = @lock.synchronize { @io.puts("#{"progress".ljust(LABEL_WIDTH)}#{text}".rstrip) }

  def finish(summary)
    @lock.synchronize do
      @io.puts("")
      @io.puts(with_time(summary, TIME_COLUMN + LABEL_WIDTH, @started))
    end
  end

  private

  def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  def with_time(text, width, started) = "#{text.ljust(width)} #{format('%.1fs', clock - started)}"

  def row(label, text)
    @lock.synchronize do
      @io.puts("#{(label unless label == @label).to_s.ljust(LABEL_WIDTH)}#{text}".rstrip)
      @label = label
    end
  end
end
