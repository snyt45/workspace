require_relative "../../harness/test/sandbox"

class LinkSandbox < Sandbox
  LINK = File.join(DOTFILES, "scripts/link.rb")

  def initialize
    super
    folder("home")
  end

  def dotfiles_file(relative, text = "正本\n") = write("dotfiles/#{relative}", text)

  def dotfiles_link(relative, to:)
    FileUtils.mkdir_p(File.dirname(path("dotfiles", relative)))
    File.symlink(to, path("dotfiles", relative))
  end

  def remove_dotfiles_file(relative) = File.delete(path("dotfiles", relative))
  def home_file(relative, text) = write("home/#{relative}", text)

  def home_link(relative, to:)
    FileUtils.mkdir_p(File.dirname(home(relative)))
    File.symlink(to, home(relative))
  end

  def outside_file(text) = write("outside", text)

  def link(*args, state_home: nil)
    run([LINK, *args], env: { "HOME" => path("home"), "DOTFILES_DIR" => path("dotfiles"), "XDG_STATE_HOME" => state_home })
  end

  def home_points_at_dotfiles?(relative, package:)
    File.symlink?(home(relative)) && File.readlink(home(relative)) == path("dotfiles", package, relative)
  end

  def home_has?(relative) = File.exist?(home(relative)) || File.symlink?(home(relative))
  def home_text(relative) = File.read(home(relative))
  def home_children(relative) = Dir.children(home(relative))

  private

  def home(relative) = path("home", relative)
end
