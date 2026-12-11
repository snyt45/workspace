require "minitest/autorun"
require_relative "../support/guard_bash_sandbox"

describe "guard_bash" do
  include GuardBashAssertions

  let(:sandbox) { GuardBashSandbox.new }
  after { sandbox.cleanup }

  describe "本番を指す語" do
    it "語を含むコマンドを止める" do
      assert_stops "kubectl --context #{GuardBashSandbox::WORD} get pods"
    end

    it "ほかのクラスタは通す" do
      assert_passes "kubectl --context example-staging-cluster get pods"
    end

    it "語のファイルの # で始まる行と空行は語ではない" do
      sandbox.words_file_says("# 見本\n\n#{GuardBashSandbox::WORD}\n")

      assert_passes "echo '# 見本'"
    end
  end

  describe "語のファイル" do
    it "ファイルが無ければ、守りが外れないよう全部止め、どのファイルかを言う" do
      sandbox.words_file_says(nil)

      assert_stops "ls", says: "production-words"
    end

    it "語が1つも無い（コメントと空行だけ）ときも全部止める" do
      sandbox.words_file_says("# 見本\n\n   \n")

      assert_stops "ls", says: "production-words"
    end
  end

  describe "反映の操作" do
    it "kubectl config を止め、configmaps の読み取りは通す" do
      assert_stops "kubectl config use-context foo"
      assert_passes "kubectl get configmaps"
    end

    it "kubectl apply を止め、kubectl diff は通す" do
      assert_stops "kubectl apply -f app.yaml"
      assert_passes "kubectl diff -f app.yaml"
    end

    it "terraform apply を止め、terraform plan は通す" do
      assert_stops "terraform apply -auto-approve"
      assert_passes "terraform plan"
    end

    it "--apply という引数を止め、--dry-run は通す" do
      assert_stops "./deploy.sh --apply"
      assert_passes "./deploy.sh --dry-run"
    end
  end

  describe "一括の更新" do
    it "brew bundle と brew upgrade を止める" do
      assert_stops "brew bundle --file=Brewfile"
      assert_stops "brew upgrade gh"
    end

    it "brew bundle を呼ぶ mise のタスク（setup・packages・tools）を止める" do
      assert_stops "mise run setup"
      assert_stops "mise r packages"
      assert_stops "mise run tools"
    end

    it "brew の読み取りと、ほかの mise のタスクは通す" do
      assert_passes "brew list --versions"
      assert_passes "brew info --cask google-japanese-ime"
      assert_passes "mise run link"
    end
  end

  describe "語の境目" do
    it "コマンド名は ; | && の後ろでも当てる" do
      assert_stops "true;kubectl apply -f app.yaml"
      assert_stops "echo ok|terraform apply"
      assert_stops "cd ~/.dotfiles && brew bundle"
    end

    it "2行目のコマンドにも当てる" do
      assert_stops "echo ok\nkubectl config view"
    end

    it "長い別の語には当てない" do
      assert_passes "kubectl-config view"
      assert_passes "terraform applyx"
      assert_passes "mise run setup-hooks"
    end

    it "--apply は前に空白が要る" do
      assert_passes "echo x--apply"
    end
  end

  it "ふつうのコマンドは通す" do
    assert_passes "git status --short"
  end
end
