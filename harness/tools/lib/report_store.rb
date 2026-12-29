class ReportStore
  DEFAULT_ROOT = "~/.local/state/herdr-app/talk"
  REPORT_FILE = /\A\d{8}-\d{6}\.json\z/

  def self.beside(report, extension) = report.sub(/\.json\z/, ".#{extension}")
  def self.names(folder) = Dir.children(folder).grep(REPORT_FILE).sort

  def initialize(root = ENV.fetch("TALK_ROOT") { File.expand_path(DEFAULT_ROOT) })
    @root = root
  end

  def folder(space) = File.join(@root, space)

  def reports = children(@root).flat_map { |space| report_names(folder(space)).map { [space, File.join(folder(space), it)] } }

  private

  def children(folder)
    Dir.children(folder)
  rescue SystemCallError
    []
  end

  def report_names(folder)
    self.class.names(folder)
  rescue SystemCallError
    []
  end
end
