module MeasuredChecks
  module_function

  def clock_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC) * 1000

  def measure
    started = clock_ms
    value, seen = yield
    [value, seen, clock_ms - started]
  end

  def report(results, limits, total_ms, time_note: "")
    ng = 0
    results.each do |name, (value, seen, ms)|
      ok = value <= limits[name]
      ng += 1 unless ok
      why = !seen.empty? && !ok ? "  「#{seen[0, 60]}」" : ""
      puts format("%s  %s  %d ≤ %d  %.2fms%s", ok ? "ok" : "ng", name, value, limits[name], ms, why)
    end
    puts format("検査 %d / ng %d（%s%.1fms）", results.size, ng, time_note, total_ms)
    exit 1 unless ng.zero?
  end
end
