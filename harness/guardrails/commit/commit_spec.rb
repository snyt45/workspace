require_relative "../../test/spec_helper"
require_relative "../../test/spec_md/spec_md_world"

RSpec.part do
  let(:world) { starting_state(["gate  閉じている", "作業場所  repo", "未送信  2"]) }
  after { world.cleanup }

  def starting_state(state)
    file = File.join(__dir__, "starting_state.rb")
    Module.new.tap { it.module_eval(File.read(file), file) }::StartingState.new(state)
  end

  requirement "送る範囲に harness/parts.yml の変更が無ければ、commit は、確認の文に何も足さない" do
    it "足さない" do
      _, reason = world.judge("git push")
      expect(reason).to eq "【guardrails/commit】push to main (main → origin/main, 2 commit(s))"
    end
  end

  requirement "parts.yml の変わった行が20行を超えると、commit は、先頭の20行と残りの数だけを確認の文に足す" do
    it "出さない" do
      long = starting_state(["gate  閉じている", "作業場所  repo", "parts.yml  25"])
      _, reason = long.judge("git push")
      expect(reason).to include("+key20: 20").and include("... and 5 more line(s)")
      expect(reason).not_to include("key21")
      long.cleanup
    end
  end

  requirement "parts.yml の変わった行がちょうど20行なら、commit は、残りの数を確認の文に足さない" do
    it "足さない" do
      exact = starting_state(["gate  閉じている", "作業場所  repo", "parts.yml  20"])
      _, reason = exact.judge("git push")
      expect(reason).to include("+key20: 20")
      expect(reason).not_to include("more line")
      exact.cleanup
    end
  end

  requirement "origin が手元より先に進んで parts.yml が変わっていても、commit は、送る変更でない行を確認の文に出さない" do
    it "出さない" do
      world_with_unsent = starting_state(["gate  閉じている", "作業場所  repo", "未送信  1"])
      other = world_with_unsent.path("clone")
      world_with_unsent.git(world_with_unsent.root, "clone", "-q", world_with_unsent.path("origin.git"), other)
      world_with_unsent.write("clone/harness/parts.yml", "ahead: 1\n")
      world_with_unsent.git(other, "add", ".")
      world_with_unsent.git(other, "commit", "-q", "-m", "ahead")
      world_with_unsent.git(other, "push", "-q", "origin", "main")
      world_with_unsent.git(world_with_unsent.path("repo"), "fetch", "-q")
      _, reason = world_with_unsent.judge("git push")
      expect(reason).not_to include("parts.yml")
      world_with_unsent.cleanup
    end
  end

  requirement "main を消す push には、parts.yml が変わっていても、commit は、変わった行を確認の文に足さない" do
    it "足さない" do
      deleting = starting_state(["gate  閉じている", "作業場所  repo", "parts.yml  2"])
      _, reason = deleting.judge("git push origin :main")
      expect(reason).to start_with("【guardrails/commit】push to main (delete")
      expect(reason).not_to include("parts.yml")
      deleting.cleanup
    end
  end

  requirement "parts.yml が行の差として読めない変更（バイナリ扱いなど）でも、commit は、変更があると確認の文に出す" do
    it "出す" do
      binary = starting_state(["gate  閉じている", "作業場所  repo", "parts.yml  2"])
      binary.write("repo/.gitattributes", "harness/parts.yml -diff\n")
      binary.git(binary.path("repo"), "add", ".gitattributes")
      binary.git(binary.path("repo"), "commit", "-q", "-m", "attributes")
      _, reason = binary.judge("git push")
      expect(reason).to include("harness/parts.yml changes: could not read the diff (changed, but the diff has no text lines")
      binary.cleanup
    end
  end
end
