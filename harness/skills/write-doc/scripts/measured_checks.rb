module MeasuredChecks
  module_function

  def report(results, limits)
    ng = 0
    results.each do |name, (value, seen)|
      ok = value <= limits[name]
      ng += 1 unless ok
      why = !seen.empty? && !ok ? "  「#{seen[0, 60]}」" : ""
      puts format("%s  %s  %d ≤ %d%s", ok ? "ok" : "ng", name, value, limits[name], why)
    end
    puts format("検査 %d / ng %d", results.size, ng)
    exit 1 unless ng.zero?
  end
end
