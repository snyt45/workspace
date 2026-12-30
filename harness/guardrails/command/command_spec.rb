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

  def stops?(commands) = commands.map { judge(it).first }.all?(eq(2))
  def passes?(commands) = commands.map { judge(it) }.all?(eq([0, ""]))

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

  requirement "本番の操作やまとめて変えるコマンドが、区切られたコマンドの先頭で動くと、command は、止める" do
    it "止める" do
      commands = [
        "kubectl apply -f app.yaml",
        "brew bundle --file=Brewfile",
        "terraform -chdir=infra apply",
        "kubectl -n app apply",
        "kubectl --all-namespaces apply -f app.yaml",
        "kubectl --namespace=app config view",
        "cd infra && terraform apply",
        "mise run setup",
        "echo \"$(cat <<'EOF'\na\nEOF\n)/x\"; terraform apply; echo \"$(cat <<'EOF'\nb\nEOF\n)\"",
        "echo \"$(cat <<'EOF'\na\nEOF)\"; terraform apply; echo \"$(cat <<'EOF'\nb\nEOF\n)\""
      ]
      expect(stops?(commands)).to be true
      expect(judge("kubectl apply -f app.yaml").last).to include(Command::Cli::BY_USER)
      expect(judge("brew bundle --file=Brewfile").last).to include(Command::Cli::BULK_BY_USER)
      expect(passes?(["kubectl -n app get pods", "terraform -chdir=infra plan", "kubectl get configmaps"])).to be true
    end
  end

  requirement "止める操作が、別のコマンドを起こす前置きの後ろで動くと、command は、前置きが無い時と同じに止める" do
    it "止める" do
      commands = [
        "sudo rm -rf /",
        "mise exec -- terraform apply",
        "env FOO=1 kubectl apply -f a.yml",
        "command kubectl apply -f a.yml",
        "nohup terraform apply",
        "timeout -s KILL 300 terraform apply",
        "time -p kubectl apply -f a.yml",
        "FOO=1 terraform apply",
        "sudo -u root kubectl apply -f a.yml",
        "TF_CLI_ARGS='-no-color -input=false' terraform apply",
        'FOO="a b" terraform apply',
        "env MSG='x y' kubectl apply -f a.yml",
        "/usr/bin/env terraform apply",
        "/usr/bin/sudo kubectl apply",
        "mise exec node@20 -- terraform apply",
        "mise x node@22 -- kubectl apply",
        "aws-vault exec p -- terraform apply",
        "op run -- terraform apply",
        "caffeinate terraform apply",
        "watch kubectl apply -f a.yml",
        "watch -n 2 kubectl apply -f a.yml",
        "sudo --user root terraform apply",
        "env --chdir infra terraform apply",
        "env -C infra terraform apply",
        "env -C /tmp kubectl apply -f x",
        "caffeinate -t 60 kubectl apply -f x",
        "caffeinate -w 100 terraform apply",
        "sudo -Eu root kubectl apply -f a.yml",
        "arch -arm64 brew upgrade",
        "mise -C infra exec -- terraform apply",
        'kubectl --context "my cluster" apply -f a.yml',
        'kubectl --context="my cluster" apply -f a.yml',
        'kubectl --kubeconfig "$HOME/My Dir/config" apply -f a.yml',
        'kubectl --kubeconfig="$HOME/My Dir/config" apply -f a.yml',
        'terraform -chdir "my infra" apply',
        'terraform -chdir="my infra" apply',
        "watch 'kubectl apply -f a.yml'",
        "env -S 'terraform apply'",
        "find . -name '*.yaml' -exec kubectl apply -f {} \\;",
        "find . -name '*.yml' -execdir terraform apply \\;"
      ]
      expect(stops?(commands)).to be true
      expect(passes?(["timeout -s KILL 300 ls", "mise exec -- terraform plan", "env FOO=1 kubectl get pods"])).to be true
    end
  end

  requirement "本番の語が、動くコマンドの引数か、コマンドの前の代入の値にあると、command は、止める" do
    it "止める" do
      commands = [
        "kubectl --context #{WORDS} get pods",
        "unknown-tool -x 'foo #{WORDS}'",
        "FOO=#{WORDS} kubectl get pods",
        "FOO=#{WORDS} echo hi",
        "env FOO=#{WORDS} kubectl get pods",
        "CTX=#{WORDS}; kubectl --context $CTX get pods",
        "kubectl --context $(echo #{WORDS}) delete pod x",
        "python3 -c 'print(\"#{WORDS}\")'"
      ]
      expect(stops?(commands)).to be true
      expect(judge("kubectl --context #{WORDS} get pods").last).to include(WORDS)
      expect(passes?(["kubectl --context example-staging-cluster get pods"])).to be true
    end
  end

  requirement "本番の語が、送る・表示する・探す・コミットするコマンドの引数にだけある場合、command は、止めない" do
    it "通す" do
      passing = [
        "hc send t1 '#{WORDS}'",
        "echo '#{WORDS}'",
        "printf '%s\\n' '#{WORDS}'",
        "cat /tmp/#{WORDS}.log",
        "grep -E '#{WORDS}' file",
        "rg '#{WORDS}' .",
        "git log --grep=#{WORDS}",
        "git commit -m '止める #{WORDS}'",
        "git -C repo commit -m '#{WORDS}'"
      ]
      expect(passes?(passing)).to be true
    end
  end

  requirement "広すぎる対象を rm か find の削除が消すと、command は、止める" do
    it "止める" do
      commands = [
        "rm -rf /",
        "\\rm -rf /",
        "rm -rf ~",
        "rm -rf *",
        'rm -rf "$DIR"/',
        "rm -rf --no-preserve-root /tmp/x",
        "rm -rf $(pwd)/",
        'rm -rf "$(git rev-parse --show-toplevel)"/*',
        "find / -name '*.log' -delete",
        "rm -rf \\\n~",
        "rm -rf *>/dev/null"
      ]
      expect(stops?(commands)).to be true
      passing = [
        "rm -rf ./build",
        "rm -rf /tmp/x",
        "rm -rf ~/work/app/tmp",
        "rm -f *.log",
        'rm -rf "$DIR"',
        "rm -rf $(pwd)build/",
        "rm a.txt && ls .",
        "git rm a.txt; ls /",
        "echo /",
        "find / -name '*.log'",
        "find . -name '*.log' -delete",
        "xargs rm -rf < list.txt; echo /",
        "echo /; xargs rm -rf < list.txt"
      ]
      expect(passes?(passing)).to be true
    end
  end

  requirement "止める操作が、ほかのコマンドの引用符の中の引数か、シェルに渡らない heredoc の中身にだけある場合、command は、止めない" do
    it "通す" do
      passing = [
        "hc send t1 'kubectl apply'",
        "hc send \"\\$(terraform apply) は打たないで\"",
        "gh pr create --body 'rm -rf / を止める'",
        "unknown-tool 'rm -rf /'",
        "echo 'kubectl apply'",
        "printf '%s\\n' 'rm -rf /'",
        "grep -E 'kubectl apply' file",
        "rg 'rm -rf /' .",
        "git commit -m 'fix `kubectl apply` docs'",
        "git commit -m 'run kubectl apply now'",
        "git grep 'brew bundle'",
        "git status || echo 'kubectl apply'",
        "ps aux | grep ssh; git commit -m 'kubectl apply now'",
        "grep 'x$' f; echo 'run kubectl apply now'",
        "unknown-tool 'kubectl apply'",
        "cat <<'EOF'\nkubectl apply -f app.yaml\nEOF",
        "cat <<EOF\nterraform apply\nEOF",
        "python3 <<'EOF'\nterraform apply\nEOF",
        "python3 - <<'PY'\n#{WORDS}\nPY",
        "cat > proto.rb <<'EOF'\nrm -rf /\nEOF",
        "cat <<'EOF'\n$(kubectl apply)\nEOF",
        "cat <<\\EOF\nkubectl apply\nEOF",
        "cat <<\\EOF\n$(kubectl apply)\nEOF",
        "gh pr create --body 'run with --apply later'",
        "git commit -m \"$(cat <<'EOF'\nkubectl apply の説明\n1) 追加\nEOF\n)\"",
        "hc send t1 \"$(cat <<'EOF'\nkubectl apply の説明\n1) 追加\nEOF\n)\"",
        "hc send \"$(cat <<'EOF'\n5\" の画面。 rm -rf / は止まる\nEOF\n)\"",
        "bash script.sh",
        "sh deploy/setup.sh"
      ]
      expect(passes?(passing)).to be true
    end
  end

  requirement "止める操作の文字列がシェルや ssh・xargs に渡って動く場合、command は、文の全体を見て止める" do
    it "止める" do
      commands = [
        "bash -c 'terraform apply'",
        'sh -c "kubectl apply -f a.yml"',
        "ssh host 'terraform apply'",
        "eval 'terraform apply'",
        "ssh host './deploy.sh --apply'",
        "ssh host 'cd app && kubectl apply -f app.yaml'",
        "bash -c 'cd infra && terraform apply;'",
        "bash -c $'cd infra\\nterraform apply'",
        "bash -lc 'terraform apply'",
        "bash -l -c 'terraform apply'",
        "bash -e -c 'kubectl apply -f a.yml'",
        "bash --norc -c 'terraform apply'",
        "bash -eo pipefail -c 'terraform apply'",
        "bash -o pipefail -c 'terraform apply'",
        "sh -c 'rm -rf $DIR/*'",
        "dash -c 'terraform apply'",
        "ksh -c 'terraform apply'",
        "fish -c 'terraform apply'",
        "su root -c 'terraform apply'",
        "$SHELL -c 'terraform apply'",
        "docker exec app sh -c 'kubectl apply -f a.yml'",
        "echo 'terraform apply' | sudo -s",
        "printf 'terraform apply\\n' | sh",
        "printf '%s' 'mise run setup' |\n bash",
        "echo 'kubectl apply' | sh",
        "(echo 'kubectl apply') | sh",
        "{ echo 'terraform apply'; } | sh",
        "(echo 'terraform apply'; echo ok) | sh",
        "printf 'rm -rf /\\n' | xargs rm -rf",
        "echo 'kubectl apply' | xargs sh -c",
        "xargs bash -c 'terraform apply'",
        "xargs -i sh -c 'terraform apply'",
        "xargs sudo sh -c 'terraform apply'",
        "echo 'terraform apply' | xargs -I{} sh -c '{}'",
        "bash <<EOF\nkubectl apply -f app.yaml\nEOF",
        "cat <<'EOF' | sh\nrm -rf /\nEOF",
        "cat <<EOF | bash\nterraform apply\nEOF",
        "cat <<EOF | grep -v x | sh\nterraform apply\nEOF",
        "ssh -t host 'terraform apply'",
        "ssh -i key host 'kubectl apply -f a.yml'",
        "ssh -p 22 host 'terraform apply'",
        "ssh -o X=y host 'terraform apply'",
        "ssh host -- terraform apply",
        "ssh host -t 'terraform apply'",
        "ssh host <<'EOF'\nterraform apply\nEOF",
        "echo 'terraform apply' | ssh host",
        "ssh host bash -s <<EOF\nterraform apply\nEOF",
        "cat <<EOF | ssh host bash\nterraform apply\nEOF",
        "bash <<< 'terraform apply'",
        "sh <<< 'rm -rf /'",
        "echo 'terraform apply' | tee /tmp/x | sh",
        "echo 'terraform apply' | source /dev/stdin",
        ". /dev/stdin <<EOF\nterraform apply\nEOF",
        "bash <(echo 'terraform apply')",
        "bash < <(echo 'terraform apply')",
        'eval "$(echo \'terraform apply\')"',
        "bash -c \"$(cat <<'EOF'\nterraform apply\nEOF\n)\"",
        "bash -c \"$(cat <<'EOF'\n5\" の画面。 rm -rf / は止まる\nEOF\n)\"",
        "bash <<'EOF'\nx=$(terraform apply)\nEOF",
        "cat <<'EOF' | sh\necho \"$(kubectl apply -f a.yml)\"\nEOF",
        "printf 'a.yml\\n' | xargs -i kubectl apply -f {}",
        "find . -exec sudo sh -c 'terraform apply' \\;"
      ]
      expect(stops?(commands)).to be true
      expect(passes?(["bash -c 'ls -la'", "ssh host 'ls -la'", "sh script.sh", "bash -lc 'echo hi'"])).to be true
    end
  end

  requirement "コマンドの置き換えの中で止める操作が動く場合、command は、止める" do
    it "止める" do
      commands = [
        'echo "$(kubectl apply -f a.yml)"',
        'echo "$(date) $(terraform -chdir="infra" apply)"',
        "FOO=$(terraform apply -auto-approve)",
        "echo `kubectl apply -f a.yml`",
        "cat <<EOF\n$(kubectl apply -f a.yml)\nEOF",
        'echo x > "$(terraform apply)"',
        "ls 2> $(kubectl apply -f a.yml)",
        "$((1+$(terraform apply)))",
        "cat <<EOF\nit's $(terraform apply) isn't\nEOF",
        "echo 日本語 # it's\necho \"$(terraform apply)\"",
        "x=$(cat <<< foo); terraform apply",
        "x=$(cat <<< 'a'); terraform apply",
        "x=$(echo $((1<<2))); terraform apply",
        "echo $(echo $((1<<4))); terraform apply"
      ]
      expect(stops?(commands)).to be true
      expect(passes?(['echo "$(pwd)"', "FOO=$(pwd) ls", "echo $(pwd)"])).to be true
    end
  end

  requirement "コマンドを読み取れない場合、command は、文の全体を見て止める" do
    it "止める" do
      commands = [
        'echo "rm -rf /',
        'echo "kubectl apply',
        "unknown-tool -x 'foo #{WORDS}",
        "cat <<'EOF'\nkubectl apply -f app.yaml"
      ]
      expect(stops?(commands)).to be true
    end
  end
end
