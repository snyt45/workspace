require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "Claude Code が起動するコマンドに渡す env" do
  settings = JSON.parse(File.read(File.join(Sandbox::DOTFILES, "claude/.claude/settings.json")))
  env_for_ai = settings.fetch("env").slice("AWS_CONFIG_FILE", "AWS_SHARED_CREDENTIALS_FILE", "KUBECONFIG")
  env_for_user = env_for_ai.transform_values { nil }
  no_other_credentials = %w[AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN].to_h { [it, nil] }
  installed = ->(tool) { ENV["PATH"].split(":").any? { File.executable?(File.join(it, tool)) } }

  let(:sandbox) { Sandbox.new }
  before do
    sandbox.write("home/.aws/credentials", "[default]\naws_access_key_id = AKIAFAKE\naws_secret_access_key = fake\n")
    sandbox.write("home/.kube/config", <<~YAML)
      apiVersion: v1
      kind: Config
      current-context: fake
      clusters: [{name: fake, cluster: {server: "http://127.0.0.1:1"}}]
      contexts: [{name: fake, context: {cluster: fake, user: fake}}]
      users: [{name: fake, user: {token: fake}}]
    YAML
  end
  after { sandbox.cleanup }

  define_method(:run_with) do |env, *command|
    skip "#{command.first} が入っていない" unless installed.(command.first)
    sandbox.run(command, env: { "HOME" => sandbox.path("home"), "AWS_EC2_METADATA_DISABLED" => "true", **no_other_credentials, **env })
  end

  it "認証情報の場所は、3つとも空のファイルを指す" do
    assert_equal %w[AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE KUBECONFIG], env_for_ai.keys.sort
    assert_equal ["", "", ""], env_for_ai.values.map { File.read(it) }
  end

  it "aws は、AI には認証情報を見つけられず、ユーザーには見つける" do
    command = %w[aws configure export-credentials]
    refute run_with(env_for_ai, *command).success?
    assert_includes run_with(env_for_user, *command).output, "AKIAFAKE"
  end

  it "kubectl は、AI にはクラスタを見つけられず、ユーザーには見つける" do
    command = %w[kubectl get pods --request-timeout=2s]
    from_ai = run_with(env_for_ai, *command)
    refute from_ai.success?
    refute_includes from_ai.output, "127.0.0.1:1"
    assert_includes run_with(env_for_user, *command).output, "127.0.0.1:1"
  end
end

describe "Claude Code の Stop の hook" do
  settings = JSON.parse(File.read(File.join(Sandbox::DOTFILES, "claude/.claude/settings.json")))
  command = settings.dig("hooks", "Stop").flat_map { it["hooks"] }.map { it["command"] }.find { it.end_with?(" end-planning") }

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  it "計画中のラベルを外すコマンドは、git と herdr の外でも、何も出さずに成功する" do
    File.symlink(Sandbox::DOTFILES, File.join(sandbox.folder("home"), ".dotfiles"))
    result = sandbox.run(["sh", "-c", command], env: { "HOME" => sandbox.path("home"), "HC_TERMINAL_ID" => nil })
    assert_equal [true, ""], [result.success?, result.output]
  end
end
