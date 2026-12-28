require "erb"
require "fileutils"
require "tmpdir"
require_relative "failed"

module Talk
  class Screenshot
    WIDTH = 824
    SCALE = 2
    SECONDS = 15
    CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    SCAFFOLD = File.join(__dir__, "scaffold.html")
    SIZE = /<html[^>]* data-talk-size="(\d+),(\d+)"/
    FONT = File.read(SCAFFOLD).match(/font:(?<size>\d+px)\S* "(?<name>[^"]+)"/).then { "#{it[:name]} #{it[:size]}" }
    COLORS = File.read(SCAFFOLD)[/:root\{(.*?)\}/, 1].scan(/--[\w-]+/).join(" ")
    STYLES = /<style\b.*?<\/style>|\sstyle\s*=\s*(?:"[^"]*"|'[^']*')/mi
    VIEWPORT_HEIGHT = /\d[dsl]?v(?:h|min|max)\b/i
    PNG_END = "IEND\xAE\x42\x60\x82".b

    attr_reader :width, :height

    def initialize(html_file, chrome: ENV.fetch("TALK_CHROME", CHROME), seconds: Float(ENV.fetch("TALK_CHROME_SECONDS", SECONDS)))
      @html_file = File.expand_path(html_file)
      @chrome = chrome
      @seconds = seconds
      @width = WIDTH
    end

    def save(png)
      fragment = read_fragment
      @deadline = now + @seconds
      folder = Dir.mktmpdir("talk")
      page = write_page(folder, fragment)
      @height = measure(folder, page)
      capture(folder, page, png)
    ensure
      FileUtils.rm_rf(folder) if folder
    end

    private

    def read_fragment
      raise Failed, "HTML のファイルがありません: #{@html_file}" unless File.file?(@html_file)
      fragment = File.read(@html_file)
      raise Failed, "HTML のファイルが空です: #{@html_file}" if fragment.strip.empty?
      raise Failed, "HTML の style で、窓の高さで変わる単位（vh・vmin・vmax）は使えません" if fragment.scan(STYLES).join.match?(VIEWPORT_HEIGHT)
      fragment
    end

    def write_page(folder, fragment)
      base = "file://#{File.dirname(@html_file).split('/').map { ERB::Util.url_encode(it) }.join('/')}/"
      page = File.join(folder, "page.html")
      values = { "{{base}}" => base, "{{width}}" => WIDTH.to_s, "{{fragment}}" => fragment }
      File.write(page, File.read(SCAFFOLD).gsub(Regexp.union(values.keys), values))
      page
    end

    def measure(folder, page)
      dom = File.join(folder, "output")
      run_chrome(folder, page, "--dump-dom") { File.read(dom).include?("</html>") }
      over, height = File.read(dom).match(SIZE)&.captures&.map(&:to_i)
      raise Failed, "HTML の大きさを測れません" unless height
      raise Failed, "HTML の中身が幅 #{WIDTH}px から #{over}px はみ出しています" if over.positive?
      raise Failed, "HTML に表示する中身がありません: #{@html_file}" if height.zero?
      height
    end

    def capture(folder, page, png)
      shot = File.join(folder, "shot.png")
      written = -> { File.exist?(shot) && File.binread(shot).end_with?(PNG_END) }
      run_chrome(folder, page, "--force-device-scale-factor=#{SCALE}", "--window-size=#{WIDTH},#{@height}",
                 "--default-background-color=00000000", "--screenshot=#{shot}", &written)
      raise Failed, "Chrome が画像を書きませんでした" unless written.call
      FileUtils.cp(shot, png)
    end

    def run_chrome(folder, page, *options, &done)
      command = [@chrome, "--headless=new", "--user-data-dir=#{File.join(folder, 'profile')}", "--no-first-run", "--use-mock-keychain",
                 "--hide-scrollbars", "--window-size=#{WIDTH},900", *options, "file://#{page}"]
      pid = spawn(*command, out: File.join(folder, "output"), err: File::NULL, pgroup: true)
      wait(pid, &done)
    rescue Errno::ENOENT, Errno::EACCES => e
      raise Failed, "Chrome を起動できません: #{e.message}"
    ensure
      stop(pid) if pid
    end

    # 理由: 本物の Chrome は、書き終えた後の片付けが長引いて終了コード 2 で終わることがあるので、終了を待たず、出力がそろった所で止める
    def wait(pid)
      until yield
        _, status = Process.wait2(pid, Process::WNOHANG)
        if status
          raise Failed, "Chrome が失敗しました（終了コード #{status.exitstatus}）" unless status.success? || yield
          return
        end
        raise Failed, "画像を #{format('%g', @seconds)} 秒以内に撮れません" if now > @deadline
        sleep 0.05
      end
    end

    def stop(pid)
      Process.kill("KILL", -pid)
      Process.wait(pid)
    rescue Errno::ESRCH, Errno::ECHILD, Errno::EPERM
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
