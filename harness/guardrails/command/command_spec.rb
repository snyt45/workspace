require_relative "../../spec_helper"
require_relative "../../../test/support/command_sandbox"

RSpec.part do
  let(:sandbox) { CommandSandbox.new }
  after { sandbox.cleanup }

  def stops(command, says: "")
    result = sandbox.guard(command)
    expect(result.exit_code).to eq(CommandSandbox::STOPPED), "止まらなかった: #{command}"
    expect(result.stderr).to start_with("【guardrails/command】")
    expect(result.stderr).to include(says)
  end

  def passes(command)
    result = sandbox.guard(command)
    expect(result.exit_code).to eq(CommandSandbox::PASSED), "止まった: #{command}\n#{result.stderr}"
    expect(result.stderr).to eq ""
  end

  requirement "本番を指すコマンドを打たせない" do
    it "本番の語を含むコマンドを止める" do
      stops "kubectl --context #{CommandSandbox::WORD} get pods"
    end

    it "ほかのクラスタは通す" do
      passes "kubectl --context example-staging-cluster get pods"
    end

    it "語のファイルの # で始まる行と空行は語ではない" do
      sandbox.words_file_says("# 見本\n\n#{CommandSandbox::WORD}\n")
      passes "echo '# 見本'"
    end
  end

  requirement "本番の語が分からない間は、守りが外れないよう全部止める" do
    it "ファイルが無ければ、全部止め、どのファイルかを言う" do
      sandbox.words_file_says(nil)
      stops "ls", says: "production-words"
    end

    it "語が1つも無い（コメントと空行だけ）ときも全部止める" do
      sandbox.words_file_says("# 見本\n\n   \n")
      stops "ls", says: "production-words"
    end
  end

  requirement "本番に反映する操作は、ユーザーが打つ" do
    it "kubectl config を止め、configmaps の読み取りは通す" do
      stops "kubectl config use-context foo"
      passes "kubectl get configmaps"
    end

    it "kubectl apply を止め、kubectl diff は通す" do
      stops "kubectl apply -f app.yaml"
      passes "kubectl diff -f app.yaml"
    end

    it "terraform apply を止め、terraform plan は通す" do
      stops "terraform apply -auto-approve"
      passes "terraform plan"
    end

    it "--apply という引数を止め、--dry-run は通す" do
      stops "./deploy.sh --apply"
      passes "./deploy.sh --dry-run"
    end
  end

  requirement "アプリと道具が一括で上がる更新は、ユーザーが打つ" do
    it "brew bundle と brew upgrade を止める" do
      stops "brew bundle --file=Brewfile"
      stops "brew upgrade gh"
    end

    it "brew bundle を呼ぶ mise のタスク（setup・packages・tools）を止める" do
      stops "mise run setup"
      stops "mise r packages"
      stops "mise run tools"
    end

    it "brew の読み取りと、ほかの mise のタスクは通す" do
      passes "brew list --versions"
      passes "brew info --cask google-japanese-ime"
      passes "mise run link"
    end
  end

  requirement "それ以外のコマンドの邪魔をしない（語の境目を正しく見る）" do
    it "コマンド名は ; | && の後ろでも当てる" do
      stops "true;kubectl apply -f app.yaml"
      stops "echo ok|terraform apply"
      stops "cd ~/.dotfiles && brew bundle"
    end

    it "2行目のコマンドにも当てる" do
      stops "echo ok\nkubectl config view"
    end

    it "長い別の語には当てない" do
      passes "kubectl-config view"
      passes "terraform applyx"
      passes "mise run setup-hooks"
    end

    it "--apply は前に空白が要る" do
      passes "echo x--apply"
    end

    it "ふつうのコマンドは通す" do
      passes "git status --short"
    end
  end
end
