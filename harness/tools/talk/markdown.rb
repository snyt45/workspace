require "json"
require "open3"
require_relative "failed"

module Talk
  module Markdown
    SCRIPT = File.join(__dir__, "markdown.mjs")
    MODULES = File.expand_path("../agent-files/render/node_modules", __dir__)
    PARTS = %w[markdown-exit shiki entities turndown turndown-plugin-gfm]
    INSTALL = "mise -C #{File.expand_path('../../..', __dir__)} run agent-files-render"

    def self.render(text, html:, source:, evidence: [])
      missing = PARTS.reject { File.directory?(File.join(MODULES, it)) }
      raise Failed, "#{missing.join(' と ')} が入っていません。次を打ってください: #{INSTALL}" unless missing.empty?
      input = JSON.generate("markdown" => text, "html" => html, "source" => source, "evidence" => evidence)
      # 理由: mise の node の shim は、打ったフォルダの版を選ぶので、版の決まったリポジトリで打つと古い node や「版が無い」になる
      output, error, status = Open3.capture3("node", SCRIPT, MODULES, stdin_data: input, chdir: __dir__)
      raise Failed, "Markdown を HTML にできません: #{error}" unless status.success?
      JSON.parse(output).values_at("markdown", "html", "source", "evidence")
    rescue Errno::ENOENT => e
      raise Failed, "Markdown を HTML にできません: #{e.message}"
    end
  end
end
