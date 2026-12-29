require "cgi/escape"
require_relative "evidence"
require_relative "evidence_html"

module Talk
  class PlaceTables
    MARKER = /<tr data-talk-place="(\d+)-(\d+)"><\/tr>/

    Row = Data.define(:cells, :entries, :others, :excerpts)
    Table = Data.define(:columns, :rows) do
      def transformed? = rows.any? { |row| row.entries.any? }
    end

    def initialize
      @tables = []
    end

    def answer(analysis)
      @tables = analysis.fetch("tables").map { |table| read_table(table) }
      Evidence.check_table(toggle_entries)
      attach_excerpts
      { "tables" => @tables.map(&:transformed?), "evidence" => excerpt_requests }
    end

    def to_html(html, highlighted)
      shown_lines = highlighted.to_a.each
      html.gsub(MARKER) do
        table = @tables.fetch(Regexp.last_match(1).to_i)
        row = table.rows.fetch(Regexp.last_match(2).to_i)
        %(<tr><td colspan="#{table.columns}">#{replacement(row, shown_lines)}</td></tr>)
      end
    end

    private

    def read_table(info)
      rows = info.fetch("rows").map { |row| read_row(row.fetch("cells")) }
      Table.new(columns: info.fetch("columns"), rows:)
    end

    def read_row(cells)
      entries = Evidence.new(cells.first.fetch("text")).entries
      Row.new(cells:, entries: entries.select(&:lines), others: entries.reject(&:lines), excerpts: nil)
    end

    def toggle_entries = @tables.flat_map { |table| table.rows.flat_map(&:entries) }

    def attach_excerpts
      @tables = @tables.map do |table|
        rows = table.rows.map { |row| row.with(excerpts: row.entries.map { |entry| Evidence.excerpt(entry) }) }
        table.with(rows:)
      end
    end

    def excerpt_requests
      all_excerpts.map { |excerpt| { "code" => excerpt.code, "name" => excerpt.language } }
    end

    def all_excerpts = @tables.flat_map { |table| table.rows.flat_map(&:excerpts) }

    def replacement(row, shown_lines)
      return plain_text(row) if row.entries.empty?
      details = row.entries.zip(row.excerpts).map do |entry, excerpt|
        shown = Evidence::Shown.new(entry:, excerpt:, highlighted: shown_lines.next)
        EvidenceHtml.new(shown, prefix: text_of(row)).details
      end
      details << plain_others(row) unless row.others.empty?
      details.join("<br>")
    end

    def plain_text(row)
      [text_of(row), row.cells.first.fetch("html").strip].reject(&:empty?).join(" ")
    end

    def plain_others(row)
      places = row.others.map { |entry| escape(entry.written) }.join("、")
      [text_of(row), places].reject(&:empty?).join(" ")
    end

    def text_of(row)
      row.cells.drop(1).map { |cell| cell.fetch("html").strip }.reject(&:empty?).join(" ")
    end

    def escape(text) = CGI.escapeHTML(text)
  end
end
