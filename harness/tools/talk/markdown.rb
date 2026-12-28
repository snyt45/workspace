require "open3"
require_relative "failed"

module Talk
  module Markdown
    SCRIPT = File.join(__dir__, "markdown.mjs")
    PARSER = File.expand_path("../agent-files/render/node_modules/markdown-exit", __dir__)
    INSTALL = "mise -C #{File.expand_path('../../..', __dir__)} run agent-files-render"

    def self.to_html(text)
      raise Failed, "markdown-exit が入っていません。次を打ってください: #{INSTALL}" unless File.directory?(PARSER)
      # 理由: mise の node の shim は、打ったフォルダの版を選ぶので、版の決まったリポジトリで打つと古い node や「版が無い」になる
      html, error, status = Open3.capture3("node", SCRIPT, PARSER, stdin_data: text, chdir: __dir__)
      raise Failed, "Markdown を HTML にできません: #{error}" unless status.success?
      html
    rescue Errno::ENOENT => e
      raise Failed, "Markdown を HTML にできません: #{e.message}"
    end
  end
end
