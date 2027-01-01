require "json"
require "open3"
require_relative "code_parts"
require_relative "../lib/failure"

module Talk
  module Markdown
    SCRIPT = File.join(__dir__, "markdown.mjs")
    MODULES = File.expand_path("../agent-files/render/node_modules", __dir__)
    PARTS = %w[markdown-exit shiki entities turndown turndown-plugin-gfm]
    INSTALL = "mise -C #{File.expand_path('../../..', __dir__)} run agent-files-render"

    Result = Data.define(:markdown, :html, :source, :evidence, :table_evidence)

    def self.render(text, html:, source:, evidence: [], tables: nil)
      check_parts
      request = { "markdown" => text, "html" => html, "source" => source, "evidence" => evidence, "tables" => !tables.nil? }
      values = run_node(request, tables, CodeParts.new)
      split_result(values, evidence.size)
    rescue Errno::ENOENT => e
      raise Failure, "Markdown を HTML にできません: #{e.message}"
    end

    def self.check_parts
      missing = PARTS.reject { File.directory?(File.join(MODULES, it)) }
      raise Failure, "#{missing.join(' と ')} が入っていません。次を打ってください: #{INSTALL}" unless missing.empty?
    end

    def self.run_node(request, tables, code_parts)
      Open3.popen3("node", SCRIPT, MODULES, chdir: __dir__) do |stdin, stdout, stderr, wait|
        errors = Thread.new { stderr.read }
        errors.report_on_exception = false
        write_line(stdin, request)
        values = read_replies(stdin, stdout, tables, code_parts)
        stdin.close unless stdin.closed?
        status = wait.value
        error = errors.value
        raise Failure, "Markdown を HTML にできません: #{error}" unless status.success?
        raise Failure, values["error"] if values.key?("error")
        values
      end
    end

    def self.read_replies(stdin, stdout, tables, code_parts)
      while (line = stdout.gets)
        message = JSON.parse(line)
        reply = answer(message, tables, code_parts)
        return message unless reply
        write_line(stdin, reply)
      end
      {}
    rescue Failure
      stdin.close unless stdin.closed?
      raise
    end

    def self.answer(message, tables, code_parts)
      case message["ask"]
      when "tables"
        raise Failure, "Markdown を HTML にできません" unless tables
        tables.answer(message)
      when "code_places" then code_parts.places(message.fetch("places"))
      when "code_html" then code_parts.html(message.fetch("parts"))
      end
    end

    # 理由: node の readline は U+2028 と U+2029 も行の区切りにし、JSON.generate はこの2文字を逃がさない
    def self.write_line(stdin, value)
      stdin.puts(JSON.generate(value).gsub("\u2028", "\\u2028").gsub("\u2029", "\\u2029"))
      stdin.flush
    end

    def self.split_result(values, evidence_count)
      highlighted = values.fetch("evidence")
      Result.new(
        markdown: values.fetch("markdown"),
        html: values.fetch("html"),
        source: values.fetch("source"),
        evidence: highlighted.take(evidence_count),
        table_evidence: highlighted.drop(evidence_count),
      )
    end

    private_class_method :check_parts, :run_node, :read_replies, :answer, :write_line, :split_result
  end
end
