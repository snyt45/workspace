require_relative "sandbox"

class LinkWorld
  LINK = File.expand_path("../../link.rb", __dir__)

  def initialize
    @sandbox = Sandbox.new
    FileUtils.mkdir_p(@sandbox.path("home"))
  end

  def cleanup
    @sandbox.cleanup
  end

  def dotfiles_file(relative, text = "正本\n")
    @sandbox.write("dotfiles/#{relative}", text)
  end

  def remove_dotfiles_file(relative)
    File.delete(@sandbox.path("dotfiles", relative))
  end

  def home_file(relative, text)
    @sandbox.write("home/#{relative}", text)
  end

  def home_link(relative, to:)
    FileUtils.mkdir_p(File.dirname(home(relative)))
    File.symlink(to, home(relative))
  end

  def outside_file(text)
    @sandbox.write("outside", text)
  end

  def run(*args)
    env = { "HOME" => @sandbox.path("home"), "DOTFILES_DIR" => @sandbox.path("dotfiles"), "XDG_STATE_HOME" => nil }
    @sandbox.run([LINK, *args], env: env)
  end

  def home_points_at_dotfiles?(relative, package:)
    File.symlink?(home(relative)) && File.readlink(home(relative)) == @sandbox.path("dotfiles", package, relative)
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
    @sandbox.path("home", relative)
  end
end
