require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  GUARDRAILS = File.join(Sandbox::DOTFILES, "harness/guardrails")
  COPIED = %w[hook lib/hook_cli.rb lib/result.rb lib/shell_lexer.rb command/cli.rb command/executed_text.rb command/wide_rm.rb]
  WORDS = "example-production-cluster"

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    COPIED.each { |file| sandbox.write(file, File.read(File.join(GUARDRAILS, file))) }
    sandbox.write("command/production-words", "#{WORDS}\n")
  end

  def judge(command)
    result = sandbox.run_ruby(sandbox.path("hook"), "command", input: { tool_input: { command: } }.to_json)
    [result.exit_code, result.stderr]
  end

  requirement "production-words に語が1つも無いと、command は、すべての Bash を止める" do
    it "止める" do
      expected = sandbox.path("command", File.basename(Command::Cli::WORDS_FILE))
      File.delete(sandbox.path("command/production-words"))
      missing = judge("ls")
      sandbox.write("command/production-words", "# comments only\n")
      commented = judge("ls")
      expect([missing.first, commented.first]).to all(eq 2)
      expect([missing.last, commented.last]).to all(include(expected))
    end
  end

  requirement "production-words の語をコマンドが含むと、command は、止める" do
    it "止める" do
      code, reason = judge("kubectl --context #{WORDS} get pods")
      expect([code, reason.include?(WORDS)]).to eq [2, true]
      expect(judge("kubectl --context example-staging-cluster get pods")).to eq [0, ""]
    end
  end

  requirement "クラスタやインフラや道具をまとめて変えるコマンドだと、command は、止める" do
    it "止める" do
      infra = judge("kubectl apply -f app.yaml")
      bulk = judge("brew bundle --file=Brewfile")
      expect([infra.first, bulk.first]).to all(eq 2)
      expect(infra.last).to include(Command::Cli::BY_USER)
      expect(bulk.last).to include(Command::Cli::BULK_BY_USER)
      expect(judge("kubectl get configmaps")).to eq [0, ""]
    end
  end

  requirement "rm が引用符・行継続・リダイレクト・バックスラッシュの中にあっても、command は、止める" do
    it "止める" do
      commands = ["\\rm -rf /", "sh -c 'rm -rf $DIR/*'", "rm -rf \\\n~", "rm -rf *>/dev/null"]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "rm や find の削除の対象が広すぎると、command は、止める" do
    it "止める" do
      commands = ["rm -rf /", "rm -rf ~", "rm -rf *", 'rm -rf "$DIR"/', "rm -rf --no-preserve-root /tmp/x", "find / -name '*.log' -delete"]
      expect(commands.map { judge(it).first }).to all(eq 2)
      expect(judge("find / -name '*.log'")).to eq [0, ""]
      expect(judge("find . -name '*.log' -delete")).to eq [0, ""]
    end
  end

  requirement "rm の対象が特定の物か、rm の区切りの後の広い対象なら、command は、止めない" do
    it "通す" do
      passing = ["rm -rf ./build", "rm -rf /tmp/x", "rm -rf ~/work/app/tmp", "rm -f *.log", 'rm -rf "$DIR"', "rm -rf $(pwd)build/", "rm a.txt && ls .", "git rm a.txt; ls /", "echo /"]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "止めるコマンドが行の途中や2行目にあっても、command は、止める" do
    it "止める" do
      commands = ["true;terraform apply", "echo ok|./deploy.sh --apply", "echo ok\nkubectl config use-context foo"]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "止める対象と名前が似ているだけのコマンドだと、command は、止めない" do
    it "通す" do
      passing = ["kubectl-config view", "terraform applyx", "mise run setup-hooks", "echo x--apply"]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "送る・表示する・探す・コミットするコマンドの引数にだけ止める操作や本番の語がある場合、command は、止めない" do
    it "通す" do
      passing = [
        "hc send t1 'kubectl apply'",
        "hc send t1 '#{WORDS}'",
        "echo 'kubectl apply'",
        "printf '%s\\n' 'rm -rf /'",
        "cat /tmp/#{WORDS}.log",
        "grep -E 'kubectl apply' file",
        "rg 'rm -rf /' .",
        "git commit -m 'fix `kubectl apply` docs'",
        "git -C repo commit -m 'kubectl apply を止める'",
        "git grep 'brew bundle'",
        "git log --grep=#{WORDS}",
        "git status || echo 'kubectl apply'",
        "ps aux | grep ssh; git commit -m 'kubectl apply now'",
        "git commit -m 'run kubectl apply now'",
        "grep 'x$' f; echo 'run kubectl apply now'"
      ]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "シェルに渡らない heredoc の中身にだけ止める操作や本番の語がある場合、command は、止めない" do
    it "通す" do
      passing = [
        "cat <<'EOF'\nkubectl apply -f app.yaml\n#{WORDS}\nEOF",
        "cat > /tmp/x <<EOF\nbrew bundle\nEOF",
        "cat <<'EOF' | grep x\nkubectl apply\nEOF",
        "python3 - <<'EOF'\nrm -rf /\nEOF",
        "cat > memo <<\\EOF\nrun kubectl apply now\nEOF",
        "cat <<-'EOF'\n run `x`; kubectl apply now\nEOF",
        "hc send t1 \"$(cat <<'EOF'\nkubectl apply\n#{WORDS}\nEOF\n)\""
      ]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "文字列を実行しうる物が同じコマンドにある場合、command は、送る文や heredoc の中身も含めて全部を判定する" do
    it "止める" do
      commands = [
        "echo 'rm -rf /' > /tmp/x.sh && sh /tmp/x.sh",
        "echo 'run kubectl apply now' > x; source x",
        "echo 'run kubectl apply now' > x; chmod +x x",
        "echo 'run kubectl apply now' | xargs",
        "echo 'run kubectl apply now' | unknown-tool",
        "echo 'run kubectl apply now'; ssh host ls",
        "echo 'run kubectl apply now'; $RUNNER x",
        "echo 'run kubectl apply now' \"$(unknown-tool `id`)\"",
        "echo x > \"$(rm -rf /)\"",
        "cat <<EOF\n$(rm -rf /)\nEOF",
        "echo x > \"a $(rm -rf /)\"",
        "echo 'run kubectl apply now' > f; echo \"$(bash f)\"",
        "echo 'rm -rf /' > /tmp/x; echo \"$(sh /tmp/x)\"",
        "echo 'rm -rf /' | python3",
        "echo 'rm -rf /' | awk '{system($0)}'",
        "git commit -m \"$(cat <<'EOF'\nm\nEOF\nterraform apply\ncat <<'EOF'\nn\nEOF\n)\"",
        "./run-tool <<'EOF' && cat x\nrun kubectl apply now\nEOF",
        "unknown-tool <<'EOF' && cat x\nrun kubectl apply now\nEOF",
        "echo 'run kubectl apply now' > x.sh && ./x.sh",
        "echo x >> ~/conf/#{WORDS}",
        "echo $'a\\'' ; kubectl apply -f a.yaml #'",
        "(x) <<'EOF' && cat x\nrun kubectl apply now\nEOF",
        "cat <<'E'OF\nx\nE\nOF\nkubectl apply -f a.yaml"
      ]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "ファイルへの書き込みと、読む・写すだけと分からないコマンドが同じコマンドにある場合、command は、送る文や heredoc の中身も含めて全部を判定する" do
    it "止める" do
      commands = [
        "echo 'run kubectl apply now' > x.sh && ./x.sh",
        "echo 'run kubectl apply now' > /tmp/x.sh && /tmp/x.sh",
        "echo 'run kubectl apply now' > x.sh && nohup ./x.sh",
        "cat > Makefile <<'EOF'\nx:\n\tkubectl apply now\nEOF\nmake x",
        "echo 'run kubectl apply now' | tee x.sh; hc run x.sh"
      ]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "書き込みの後が読む・写すコマンドか git commit の場合や、書き込み先が /dev/null だけの場合、command は、送る文を止めない" do
    it "通す" do
      passing = [
        "echo 'run kubectl apply now' > memo.txt && git commit -m memo",
        "echo 'run kubectl apply now' > memo.txt; cp memo.txt /tmp/memo.txt",
        "hc send t1 'run kubectl apply now' 2>/dev/null"
      ]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "表示した文字列や heredoc の中身がシェルに渡る場合、command は、実行するコマンドとして判定して止める" do
    it "止める" do
      commands = [
        "bash <<EOF\nkubectl apply -f app.yaml\nEOF",
        "cat <<'EOF' | sh\nrm -rf /\nEOF",
        "cat <<EOF | bash\nterraform apply\nEOF",
        "echo 'kubectl apply' | sh",
        "(echo 'kubectl apply') | sh",
        "printf '%s' 'mise run setup' |\n bash"
      ]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "xargs の後に止める操作か広すぎる削除がある場合、command は、止める" do
    it "止める" do
      commands = ["xargs rm -rf /", "xargs kubectl apply -f app.yaml", "echo x | xargs -n 1 terraform apply", "find . | xargs rm -rf ./*"]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "kubectl か terraform とサブコマンドの間に選択肢がある場合、command は、選択肢が無い時と同じに止める" do
    it "止める" do
      commands = [
        "terraform -chdir=infra apply",
        "kubectl -n app apply",
        "kubectl --context stg apply",
        "kubectl --namespace=app config view",
        "kubectl --all-namespaces apply -f app.yaml"
      ]
      expect(commands.map { judge(it).first }).to all(eq 2)
      expect(["kubectl -n app get pods", "terraform -chdir=infra plan"].map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "止める操作を引用符でシェルや ssh に渡した場合、command は、止める" do
    it "止める" do
      commands = [
        "bash -c 'terraform apply'",
        "sh -c \"kubectl apply -f a.yml\"",
        "ssh host 'terraform apply'",
        "eval 'terraform apply'",
        "ssh host './deploy.sh --apply'",
        "bash -c 'cd infra && terraform apply;'",
        "bash -c $'cd infra\\nterraform apply'",
        "printf 'terraform apply\\n' | sh"
      ]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "シェルや ssh に引用符で渡した物が読むだけの操作の場合、command は、止めない" do
    it "通す" do
      passing = ["bash -c 'terraform plan'", "ssh host 'kubectl get pods'", "bash -c 'brew bundle check'", "ssh host 'cd app && brew bundle check'"]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "止める操作の語に引用符・バックスラッシュ・行継続が混ざる場合、command は、止める" do
    it "止める" do
      commands = ["terraform 'apply'", "\"terraform\" apply", "\\terraform apply", "terraform \\\n  apply", "terraform app\\\nly", "$'terraform' apply", "terraform -chdir='a b' apply"]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "止める操作のすぐ前か後に区切りの記号か丸括弧がある場合、command は、止める" do
    it "止める" do
      commands = ["terraform apply;ls", "terraform apply&", "terraform apply|cat", "terraform apply>log", "(terraform apply)", "x=$(terraform apply)", "case x in x)terraform apply;; esac","brew upgrade;ls"]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "読むだけのコマンドの引数にシェルや ssh の名前がある場合、command は、送る文やコミットの文に書いた操作では止めない" do
    it "通す" do
      passing = ["ps aux | grep ssh; git commit -m 'run kubectl apply now'", "rg bash .; hc send t1 'kubectl apply'"]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
    it "読むだけのコマンドの出力がシェルに渡るなら止める" do
      expect(judge("echo 'kubectl apply' | grep ssh | sh").first).to eq 2
    end
  end

  requirement "brew bundle check と brew bundle list を、command は、止めない" do
    it "通す" do
      passing = ["brew bundle check", "brew bundle list", "brew bundle check --verbose --file=Brewfile"]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
      expect(["brew bundle", "brew bundle install", "brew upgrade"].map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "実行するかどうかを見分けられないコマンドに止める操作がある場合、command は、止める" do
    it "止める" do
      commands = [
        "ssh host 'cd app && kubectl apply -f app.yaml'",
        "mise exec -- terraform apply",
        "sudo rm -rf /",
        "unknown-tool -x 'foo #{WORDS}'",
        'echo "rm -rf /'
      ]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end
end
