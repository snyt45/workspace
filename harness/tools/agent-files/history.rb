require "fileutils"
require_relative "copies"
require_relative "../lib/failure"
require_relative "file_kind"

module AgentFiles
  TIME_FORMAT = "%Y-%m-%d %H:%M:%S"

  Entry = Data.define(:time, :from, :title, :path, :source) do
    def history_line = to_h.values.join("\t") + "\n"

    # 元のファイルの拡張子（Markdown は HTML に描いた写しでなく、元の md）。無ければ "-"
    def kind = File.extname(source).delete_prefix(".").downcase.then { it.empty? ? "-" : it }
  end

  class History
    KEEP_LINES = 200
    # 履歴を書き換える間の待ちの上限。Stop hook の timeout（15秒）より短くし、待ち切れなければ理由を出して失敗する
    LOCK_WAIT_SECONDS = 10
    LOCK_POLL_SECONDS = 0.05

    def initialize(state_dir = ENV["XDG_STATE_HOME"] || File.join(Dir.home, ".local/state"))
      @state_dir = state_dir
      @file = File.join(state_dir, "reads.tsv")
      @copies = Copies.new(File.join(state_dir, "reads"))
    end

    def entries
      return [] unless File.exist?(@file)
      File.readlines(@file, chomp: true).filter_map do |line|
        fields = line.split("\t", -1)
        Entry.new(*fields) if fields.size == Entry.members.size
      end
    end

    def add(file, title, from)
      file = File.absolute_path(file)
      raise Failure, "no such file: #{file}" unless File.file?(file)
      source = File.realpath(file)
      with_lock { write_entry(source, title, from) }
    end

    def add_from_reply(path, from)
      return unless File.file?(path)
      source = File.realpath(path)
      return if @copies.holds?(source) || listed_and_fresh?(source)
      with_lock do
        entry = entries.find { it.source == source }
        return if entry && !@copies.stale?(entry)
        write_entry(source, entry ? entry.title : FileKind.title_of(source), entry ? entry.from : from)
      end
    end

    private

    # ロックの外の素早い判断。ロックの中で読み直して、もう一度決める
    def listed_and_fresh?(source)
      entry = entries.find { it.source == source }
      entry && !@copies.stale?(entry)
    end

    # 履歴を読む → 写しを作る → 書く → 要らない写しを消す、を1つのロックの中でする
    def write_entry(source, title, from)
      now = Time.now
      path = @copies.needed?(source) ? @copies.make(source, now, title) : source
      kept = entries.reject { it.source == source }.last(KEEP_LINES - 1)
      write_and_drop_unlisted_copies(kept + [Entry.new(now.strftime(TIME_FORMAT), without_separators(from), without_separators(title), path, source)])
      path
    end

    def without_separators(text) = text.gsub(/[\t\r\n]+/, " ")

    # ロックは履歴でなく別のファイルにかける（履歴は置き換えで差し替わる）。flock はプロセスが落ちると外れる
    def with_lock
      FileUtils.mkdir_p(@state_dir)
      File.open(File.join(@state_dir, "reads.lock"), File::RDWR | File::CREAT, 0o644) do |lock|
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + LOCK_WAIT_SECONDS
        until lock.flock(File::LOCK_EX | File::LOCK_NB)
          raise Failure, "the history has been locked for #{LOCK_WAIT_SECONDS} seconds; try again" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          sleep LOCK_POLL_SECONDS
        end
        yield
      end
    end

    def write_and_drop_unlisted_copies(list)
      FileUtils.mkdir_p(@state_dir)
      replace(list.map(&:history_line).join)
      @copies.drop_unlisted(list.map(&:path))
    end

    # 同じフォルダの一時ファイルに書いてから置き換える。一覧を開いた側は、書きかけの履歴を読まない。
    # 履歴がリンクならリンク先を置き換え、権限は元のまま
    def replace(text)
      target = File.symlink?(@file) ? File.realpath(@file) : @file
      temporary = "#{target}.#{Process.pid}.tmp"
      File.write(temporary, text)
      File.chmod(File.stat(target).mode & 0o7777, temporary) if File.exist?(target)
      File.rename(temporary, target)
    ensure
      File.delete(temporary) if temporary && File.exist?(temporary)
    end
  end
end
