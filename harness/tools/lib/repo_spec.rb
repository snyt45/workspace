require "tmpdir"
require_relative "../../test/spec_helper"
require_relative "repo"

RSpec.part do
  requirement "索引に入れた直後に同じ大きさで書き換えたファイルを、repo は、書き換えた後の中身で今の木にする" do
    it "書き換えた後の中身にする" do
      dir = Dir.mktmpdir
      system("git init -q", chdir: dir)
      file = File.join(dir, "a.txt")
      past = Time.now - 60
      File.write(file, "1\n")
      File.utime(past, past, file)
      system("git add a.txt", chdir: dir)
      File.utime(past, past, File.join(dir, ".git", "index"))
      File.write(file, "2\n")
      File.utime(past, past, file)
      repo = Repo.new(dir)
      expect(repo.git("show", "#{repo.tree_now}:a.txt")).to eq "2\n"
    end
  end
end
