class Gate
  Failed = Class.new(StandardError)

  class State
    KEYS = %w[plan base carried attempts passed]

    def initialize(file)
      @file = file
    end

    def open? = File.exist?(@file)

    def create(plan:, base:, carried:) = write("plan" => plan, "base" => base, "carried" => carried, "attempts" => [], "passed" => nil, "approved_comments" => [])

    KEYS.each { |key| define_method(key) { read.fetch(key) } }

    def approved_comments = read.fetch("approved_comments", [])

    def approve_comments(comments) = write(read.merge("approved_comments" => comments))

    def add_attempt(attempt) = write(read.merge("attempts" => attempts + [attempt]))

    def pass(value) = write(read.merge("passed" => value))

    def delete = File.delete(@file)

    private

    def read
      raise Failed, "gate is not open (gate start)" unless open?
      JSON.parse(File.read(@file))
    end

    def write(data) = File.write(@file, JSON.pretty_generate(data))
  end
end
