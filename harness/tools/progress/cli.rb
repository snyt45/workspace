require_relative "plan_list"
require_relative "plans"
require_relative "works"
require_relative "board"

module Progress
  class Cli
    USAGE = <<~TEXT
      progress - print the repository's plans and gate records as JSON (read-only)
      usage: progress --list <plan list md> [--plans <plan yml folder>] [<repository>]   (default: the current directory)
        --list  the plan list markdown, relative to the repository (required)
        --plans the folder of plan yml files, relative to the repository (optional)
        exits 1 with the reason on stderr when the plan list or git cannot be read.
    TEXT

    def initialize(argv)
      @argv = argv
    end

    def call
      return help if %w[-h --help].include?(@argv[0])
      read_arguments
      return usage_error if @list.to_s.empty?
      print_board(File.expand_path(@repo.to_s.empty? ? Dir.pwd : @repo))
    end

    private

    def read_arguments
      args = @argv.dup
      until args.empty?
        case (arg = args.shift)
        when "--list" then @list = args.shift
        when "--plans" then @plans = args.shift
        else @repo = arg
        end
      end
    end

    def help
      puts USAGE
      0
    end

    def usage_error
      warn USAGE
      1
    end

    def print_board(repo)
      plans = Plans.new(@plans.to_s.empty? ? nil : File.join(repo, @plans))
      groups = PlanList.new(repo, @list).groups
      puts Board.new(groups, Works.new(repo, plans).call).json
      0
    rescue StandardError => e
      warn "progress: #{e.message}"
      1
    end
  end
end
