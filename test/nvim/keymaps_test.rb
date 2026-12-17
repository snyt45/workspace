require "minitest/autorun"
require_relative "../support/nvim_sandbox"

describe "nvim のキーマップ" do
  sandbox = NvimSandbox.new
  keys = sandbox.keymaps_on_a_tracked_file
  sandbox.cleanup
  leader = ","

  it "バッファに後から付くキー（LSP の gd、gitsigns の ,gb）を読めている" do
    [%w[gd LSP], %w[,gb gitsigns]].each do |lhs, by|
      assert_includes keys, NvimSandbox::Keymap.new("n", lhs, "buffer"), "#{by} が付けるキーを読めていない"
    end
  end

  it "聞く・送るキーが付いていて、旧い ,a○ は無い" do
    lhs = keys.select { it.scope == "global" }.map(&:lhs)
    %w[,k ,K ,a ,A ,m ,M ,s ,S].each { assert_includes lhs, it }
    assert_equal [], lhs.grep(/\A,a./)
  end

  it "leader のキーどうしと、バッファのキーを含む組で、あるキーが別のキーの頭になっていない（短い方で timeoutlen 待たされる）" do
    assert_operator keys.count { it.lhs.start_with?(leader) }, :>, 5, "leader のキーを読めていない"

    clashes = keys.product(keys).select do |short, long|
      short.mode == long.mode && long.lhs.length > short.lhs.length && long.lhs.start_with?(short.lhs) &&
        ((short.lhs.start_with?(leader) && long.lhs.start_with?(leader)) || [short.scope, long.scope].include?("buffer"))
    end
    assert_equal [], clashes.map { |short, long| "#{short.mode}:#{short.lhs}（#{short.scope}） < #{long.lhs}（#{long.scope}）" }.uniq.sort
  end
end
