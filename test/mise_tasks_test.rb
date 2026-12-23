require "minitest/autorun"
require_relative "../harness/test/sandbox"

describe "mise.toml のタスク" do
  tasks = File.read(File.join(Sandbox::DOTFILES, "mise.toml")).split(/^\[tasks\.([\w-]+)\]\n/).drop(1).each_slice(2).to_h do |name, body|
    [name, body[/^depends = \[(.*)\]/, 1].to_s.scan(/"([^"]+)"/).flatten]
  end
  reaches = ->(name, seen = []) { tasks.fetch(name).flat_map { |dep| seen.include?(dep) ? [] : [dep] + reaches.(dep, seen + [name]) } }

  it "packages（brew bundle）を depends で呼ぶのは setup だけ（ほかは wait_for で順番だけ決める）" do
    assert_includes tasks.keys, "packages"
    assert_includes tasks.fetch("setup"), "packages"
    assert_equal [], (tasks.keys - %w[setup packages]).select { reaches.(it).include?("packages") }
  end

  it "setup はすべてのタスクを depends に持つ" do
    assert_equal [], tasks.keys - %w[setup test] - tasks.fetch("setup")
  end
end
