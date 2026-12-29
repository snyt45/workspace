require_relative "evidence"
require_relative "evidence_html"

module Talk
  class PlaceTables
    MARKER = /<div data-talk-places="(\d+)"><\/div>/

    Row = Data.define(:cells, :entries, :excerpts)
    Table = Data.define(:rows) do
      def transformed? = rows.any? { |row| row.entries.any?(&:lines) }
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
        details(table, shown_lines)
      end
    end

    private

    def read_table(info)
      Table.new(rows: info.fetch("rows").map { |row| read_row(row.fetch("cells")) })
    end

    def read_row(cells)
      entries = Evidence.new(cells.first.fetch("text")).entries
      Row.new(cells:, entries:, excerpts: nil)
    end

    def toggle_entries = @tables.flat_map { |table| table.rows.flat_map { |row| row.entries.select(&:lines) } }

    def attach_excerpts
      @tables = @tables.map do |table|
        rows = table.rows.map { |row| row.with(excerpts: row.entries.map { |entry| Evidence.excerpt(entry) }) }
        table.with(rows:)
      end
    end

    def excerpt_requests
      all_excerpts.map { |excerpt| { "code" => excerpt.code, "name" => excerpt.language } }
    end

    def all_excerpts = @tables.flat_map { |table| table.rows.flat_map(&:excerpts) }.compact

    def details(table, shown_lines)
      items = table.rows.map do |row|
        places = row.entries.any?(&:lines) ? shown_places(row, shown_lines) : [cell_place(row)]
        EvidenceHtml::Item.new(text_html: text_of(row), places: places.compact)
      end
      EvidenceHtml.new("読む順 #{table.rows.size}件", items).details
    end

    def shown_places(row, shown_lines)
      row.entries.zip(row.excerpts).map do |entry, excerpt|
        Evidence::Shown.new(entry:, excerpt:, highlighted: excerpt && shown_lines.next)
      end
    end

    def cell_place(row)
      html = row.cells.first.fetch("html").strip
      EvidenceHtml::HtmlPlace.new(html:) unless html.empty?
    end

    def text_of(row)
      row.cells.drop(1).map { |cell| cell.fetch("html").strip }.reject(&:empty?).join(" ")
    end
  end
end
