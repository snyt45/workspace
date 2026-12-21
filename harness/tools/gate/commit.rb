class Gate::Commit
  def initialize(repo, index_file)
    @repo, @index = repo, index_file
  end

  # 理由: git commit -- <パス> は、フォルダがリンクに置き換わると、元のファイルの削除とリンクの追加を黙って落とす。HEAD から作った別の索引に、見せた変更だけを載せてコミットする
  def call(paths, message)
    env = { "GIT_INDEX_FILE" => @index }
    present, gone = paths.partition { @repo.present?(it) }
    @repo.git("read-tree", "HEAD", env:)
    @repo.git("update-index", "--force-remove", "--", *gone, env:) unless gone.empty?
    @repo.git("update-index", "--add", "--replace", "--", *present, env:) unless present.empty?
    @repo.git("commit", "-q", "-m", message, env:)
    @repo.git("reset", "-q", "HEAD", "--", *paths)
  ensure
    FileUtils.rm_f(@index)
  end
end
