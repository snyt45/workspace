require_relative "sandbox"

class LinkSandbox < Sandbox
  LINK = File.expand_path("../../link.rb", __dir__)

  def initialize
    super
    folder("home")
  end

  def dotfiles_file(relative, text = "正本\n")
    write("dotfiles/#{relative}", text)
  end

  def remove_dotfiles_file(relative)
    File.delete(path("dotfiles", relative))
  end

  def home_file(relative, text)
    write("home/#{relative}", text)
  end

  def home_link(relative, to:)
    FileUtils.mkdir_p(File.dirname(home(relative)))
    File.symlink(to, home(relative))
  end

  def outside_file(text)
    write("outside", text)
  end

  def link(*args)
    run([LINK, *args], env: { "HOME" => path("home"), "DOTFILES_DIR" => path("dotfiles"), "XDG_STATE_HOME" => nil })
  end

  def home_points_at_dotfiles?(relative, package:)
    File.symlink?(home(relative)) && File.readlink(home(relative)) == path("dotfiles", package, relative)
  end

  def home_has?(relative)
    File.exist?(home(relative)) || File.symlink?(home(relative))
  end

  def home_text(relative)
    File.read(home(relative))
  end

  def home_children(relative)
    Dir.children(home(relative))
  end

  private

  def home(relative)
    path("home", relative)
  end
end
