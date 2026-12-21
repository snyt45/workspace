require "fileutils"
require "open3"
require_relative "failed"
require_relative "file_kind"

module AgentFiles
  class Copies
    BIN_DIR = File.dirname(File.realpath(__FILE__))
    # 読ませる HTML の土台の CSS。足す時に写しの中（<style>）へ入れる。HTML は <link href="agent-files.css"> と書くだけでよい
    SHARED_CSS = File.join(BIN_DIR, "agent-files.css")
    # comark の Markdown を、部品と CSS を中に入れた1枚の HTML に描く道具（node。npm ci は mise run agent-files-render）
    RENDER = File.join(BIN_DIR, "render/render.mjs")
    SHARED_CSS_LINK = /<link\b[^>]*\bhref\s*=\s*(?:"agent-files\.css"|'agent-files\.css'|agent-files\.css(?=[\s>\/]))[^>]*>/i

    def initialize(dir)
      @dir = dir
    end

    def needed?(file) = FileKind.comark?(file) || gone_after_restart?(file) || links_shared_css?(file)

    def make(file, now, title)
      FileUtils.mkdir_p(@dir)
      name = "#{now.strftime('%Y%m%d-%H%M%S-%L')}-#{File.basename(file)}"
      return File.join(@dir, name.sub(/\.[^.]+\z/, ".html")).tap { File.write(it, render_comark(file, title)) } if FileKind.comark?(file)
      File.join(@dir, name).tap do |target|
        FileKind.html?(file) ? File.write(target, with_shared_css_inside(File.read(file).scrub)) : FileUtils.cp(file, target)
      end
    end

    # 写し（Markdown の HTML・/tmp の物・CSS 入りの HTML）は、元が変わると古いままになる。写しでない行は元を直接開くので古くならない
    def stale?(entry) = entry.path != entry.source && (!File.file?(entry.path) || File.mtime(entry.source) > File.mtime(entry.path))

    def holds?(file) = file.start_with?(real_dir + "/")

    def drop_unlisted(paths)
      listed = paths.filter_map { top_of(it) }
      Dir.children(@dir).each { FileUtils.rm_rf(File.join(@dir, it)) unless listed.include?(it) } if Dir.exist?(@dir)
    end

    private

    def real_dir = Dir.exist?(@dir) ? File.realpath(@dir) : @dir

    # 写しのフォルダの直下の名前（写しでないパスは nil）
    def top_of(path) = path.start_with?(@dir + "/") ? path.delete_prefix(@dir + "/").split("/").first : nil

    def gone_after_restart?(file) = file.start_with?(File.realpath("/tmp") + "/")

    def links_shared_css?(file) = FileKind.html?(file) && File.read(file).scrub.match?(SHARED_CSS_LINK)

    # 写しの HTML は外のファイルを読まない1枚にする（GitHub の PR・issue に付ける時もそのまま使える）
    def with_shared_css_inside(html) = html.sub(SHARED_CSS_LINK) { "<style>#{File.read(SHARED_CSS)}</style>" }

    def render_comark(file, title)
      raise Failed, "run mise run agent-files-render first (no #{File.dirname(RENDER)}/node_modules)" unless File.directory?(File.join(File.dirname(RENDER), "node_modules"))
      html, error, status = Open3.capture3("node", RENDER, file, title, SHARED_CSS)
      raise Failed, "could not draw #{file}: #{error.strip}" unless status.success?
      html
    end
  end
end
