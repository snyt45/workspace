require "json"
require "open3"
require_relative "failed"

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
      values = run_node(request, tables)
      split_result(values, evidence.size)
    rescue Errno::ENOENT => e
      raise Failed, "Markdown を HTML にできません: #{e.message}"
    end

    def self.check_parts
      missing = PARTS.reject { File.directory?(File.join(MODULES, it)) }
      raise Failed, "#{missing.join(' と ')} が入っていません。次を打ってください: #{INSTALL}" unless missing.empty?
    end

    def self.run_node(request, tables)
      Open3.popen3("node", SCRIPT, MODULES, chdir: __dir__) do |stdin, stdout, stderr, wait|
        errors = Thread.new { stderr.read }
        errors.report_on_exception = false
        write_requests(stdin, stdout, request, tables, errors)
        output = stdout.read
        status = wait.value
        error = errors.value
        raise Failed, "Markdown を HTML にできません: #{error}" unless status.success?
        JSON.parse(output)
      end
    end

    def self.write_requests(stdin, stdout, request, tables, errors)
      write_line(stdin, request)
      send_table_answers(stdin, stdout, tables, errors) if tables
      stdin.close
    rescue Errno::EPIPE
      nil
    end

    def self.send_table_answers(stdin, stdout, tables, errors)
      line = stdout.gets
      unless line
        stdin.close
        raise Failed, "Markdown を HTML にできません: #{errors.value}"
      end
      write_line(stdin, tables.answer(JSON.parse(line)))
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

    private_class_method :check_parts, :run_node, :write_requests, :send_table_answers, :write_line, :split_result
  end
end
