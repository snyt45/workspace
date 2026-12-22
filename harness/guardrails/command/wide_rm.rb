module Command
  class WideRm
    SUBSTITUTION = /\$\(((?:[^()]|\([^()]*\))*)\)|`([^`]*)`/
    SUBSTITUTED = "${_}"
    REDIRECTION_SIGN = /&>|[<>]&|[<>]/
    SEPARATOR = /[;&|\n]/
    RM = %r{(?:\A|/)rm\z}
    FIND = %r{(?:\A|/)find\z}
    HOME = %r{\A(?:~|\$HOME(?!\w)|\$\{HOME(?:[:?\-][^\}]*)?\}|/+Users/+(?:\$USER|\$\{USER\}))}
    VARIABLE = /\$(?<braced>\{(?:[^{}]|\g<braced>)*\})|\$(?:\w+|[@*])/

    def initialize(command, home: Dir.home)
      @command = command
      @home = home
    end

    def finding
      segments.lazy.filter_map { finding_of_rm(it) || finding_of_find(it) }.first
    end

    private

    def segments
      text = @command.gsub("\\\n", " ").gsub(/\\[;&|]/, " ").delete("\"'\\")
      one_word_braces = with_substitutions_apart(text).gsub(/\$\{[^{}]*\}/) { it.delete(" \t") }
      one_word_braces.gsub(REDIRECTION_SIGN, " ").tr("()", " ").split(SEPARATOR).map(&:split)
    end

    def with_substitutions_apart(text)
      apart = []
      replaced = text.gsub(SUBSTITUTION) do
        apart << "#{$1}#{$2}"
        SUBSTITUTED
      end
      apart.empty? ? text : with_substitutions_apart([replaced, *apart].join("\n"))
    end

    def finding_of_rm(words)
      start = words.index { it.match?(RM) }
      return unless start
      args = words.drop(start + 1)
      return "`#{shown(args.join(" "))}` turns off the protection of the root" if args.any? { it.start_with?("--no-preserve") }
      args.lazy.filter_map { root_or_home(it) || everything_here(it) || empty_variable(it) }.first
    end

    def finding_of_find(words)
      start = words.index { it.match?(FIND) }
      return unless start
      args = words.drop(start + 1)
      return unless args.any? { it == "-delete" || it.match?(RM) }
      starts = args.drop_while { it.match?(/\A-[HLPXdsxEf]+\z/) }.take_while { !it.start_with?("-") }
      starts.lazy.filter_map { root_or_home(it) }.first
    end

    def root_or_home(target)
      path = target.sub(HOME) { @home }
      return unless path.start_with?("/")
      path = File.expand_path("/#{named_levels(path).join('/')}")
      return "`#{shown(target)}` is the home folder or everything in it" if path.casecmp?(@home)
      "`#{shown(target)}` is the filesystem root, a top-level folder, or everything in it" if File.dirname(path) == "/"
    end

    def everything_here(target)
      "`#{shown(target)}` means everything in a folder" if nameless?(target)
    end

    def empty_variable(target)
      rest = target.gsub(VARIABLE, "")
      "`#{shown(target)}` becomes the filesystem root when the variable is empty" if rest.start_with?("/") && nameless?(rest)
    end

    def nameless?(path) = named_levels(path).all? { it == "." || it == ".." }

    def named_levels(path) = path.split("/").reject { it.empty? || wildcard_only?(it) }

    def wildcard_only?(level) = level.include?("*") && level.match?(/\A[*{},.?]+\z/)

    def shown(target) = target.gsub(SUBSTITUTED, "$(...)")
  end
end
