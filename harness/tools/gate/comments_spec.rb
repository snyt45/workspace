require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "comments"
require_relative "../lib/change"
RSpec.part do
  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }
  after { world.cleanup }
  before { world.git(repo, "commit", "-q", "--allow-empty", "-m", "first") }
  def added_comments(within: nil)
    Gate::Comments.new(Change.new(Repo.new(repo), from: "HEAD", tree: Repo.new(repo).tree_now, within:)).call
  end

  requirement "gate は、HEAD と違うファイルに足されたコメントだけをファイルと行で出し、無ければ何も出さない" do
    it "新しいファイルと既存ファイルの足した行を出し、字下げだけの変更とコメントの移し替えは出さない" do
      world.write("repo/app/b.rb", "# 前から\nx = 1\n")
      world.write("repo/app/old.rb", "# 前から\nx = 1\n")
      world.git(repo, "add", "app/b.rb", "app/old.rb")
      world.git(repo, "commit", "-q", "-m", "more")
      world.write("repo/app/new.rb", "x = 1\n# 説明\n")
      world.git(repo, "add", "-N", "app/new.rb")
      world.write("repo/app/b.rb", "# 前から\nx = 1\n  # 足した\n")
      found = added_comments
      expect(found.join("\n")).to include("app/new.rb:2", "# 説明", "app/b.rb:3", "# 足した")
      expect(found.join("\n")).not_to include("# 前から")
      world.git(repo, "add", "-A")
      world.git(repo, "commit", "-q", "-m", "clean")
      world.write("repo/app/c.rb", "# 前から\nx = 1\n")
      world.git(repo, "add", "app/c.rb")
      world.git(repo, "commit", "-q", "-m", "c")
      world.write("repo/app/c.rb", "if y\n  # 前から\n  x = 1\nend\n")
      world.git(repo, "mv", "app/old.rb", "app/renamed.rb")
      none = added_comments
      expect(none).to be_empty
    end
  end

  requirement "gate は、annotate が書くテーブルの一覧を足しても書き直しても出さず、人が書いたコメントだけを出す" do
    schema = <<~RUBY
      # == Schema Information
      #
      # Table name: staff_roles
      #
      #  id                              :bigint           not null, primary key
      #  all_permissions(true なら全権限) :boolean          default(FALSE), not null
      #  role_name                       :string(25)       not null
      #
      # Indexes
      #
      #  index_staff_roles_on_store_id  (store_id) UNIQUE
      #
      # Foreign Keys
      #
      #  fk_rails_...  (store_id => stores.id) ON DELETE => cascade
      #
    RUBY

    it "一覧を足しても、カラムを足して書き直しても、何も出さない" do
      world.write("repo/app/role.rb", "#{schema}class Role\nend\n")
      added = added_comments
      world.git(repo, "add", "app/role.rb")
      world.git(repo, "commit", "-q", "-m", "role")
      world.write("repo/app/role.rb", "#{schema.sub("#  role_name", "#  level(段階（0: 低い）)          :integer          not null\n#  role_name")}class Role\nend\n")
      expect([added, added_comments]).to eq [[], []]
    end

    it "一覧のすぐ下とクラスの中に人が足したコメントは出す" do
      world.write("repo/app/role.rb", "#{schema}# 店ごとの役割\nclass Role\n  #  権限  は配列\nend\n")
      expect(added_comments).to eq ["app/role.rb:17（# 店ごとの役割）", "app/role.rb:19（#  権限  は配列）"]
    end
  end

  requirement "gate は、並べたファイルのコメントだけを出し、空なら何も出さない" do
    it "並べたファイルの足したコメントだけを出し、空なら何も出さない" do
      world.write("repo/app/b.rb", "x = 1\n")
      world.git(repo, "add", "app/b.rb")
      world.git(repo, "commit", "-q", "-m", "b")
      world.write("repo/app/carried.rb", "# 持ち込み\n")
      world.write("repo/app/b.rb", "x = 1\n# 足した\n")
      only_b = added_comments(within: ["app/b.rb"]).join("\n")
      only_carried = added_comments(within: ["app/carried.rb"]).join("\n")
      empty = added_comments(within: [])
      expect(only_b).to include("app/b.rb:2", "# 足した")
      expect(only_b).not_to include("carried.rb")
      expect(only_carried).to include("app/carried.rb:1", "# 持ち込み")
      expect(empty).to be_empty
    end
  end

  requirement "拡張子の無いスクリプトにコメントを足すと、gate は、1行目の引数や env があっても見つける" do
    it "引数の有り無しと env の有り無しの1行目で、どれも足したコメントを出す" do
      first_lines = ["#!/opt/ruby/bin/ruby", "#!/opt/ruby/bin/ruby -EUTF-8", "#!/bin/sh -e", "#!/usr/bin/env ruby", "#!/usr/bin/env -S LANG=C ruby -w"]
      first_lines.each_with_index { |line, index| world.write("repo/tool#{index}", "#{line}\n# 足した\n") }
      expect(added_comments).to eq first_lines.each_index.map { "tool#{it}:2（# 足した）" }
    end
  end

  requirement "gate は、理由・例のラベルと shebang と道具への指示のコメントを出さない" do
    it "ラベルの付いたコメントと shebang と道具への指示だけを足すと何も出さない" do
      world.write("repo/app/tool.sh", "x=1\n")
      world.git(repo, "add", "app/tool.sh")
      world.git(repo, "commit", "-q", "-m", "tool")
      world.write("repo/app/tool.sh", "#!/bin/sh\n# 理由: Safari は 100vh にツールバーを含める\n# 例: ~/work/toypo-api\n# shellcheck disable=SC2086\nx=1\n")
      run = added_comments
      expect(run).to be_empty
    end
  end
end
