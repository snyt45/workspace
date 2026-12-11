require "json"
require "open3"

module HookRunner
  RUBY = "/usr/bin/ruby".freeze

  Result = Struct.new(:stdout, :stderr, :status) do
    def json
      stdout.empty? ? nil : JSON.parse(stdout)
    end
  end

  module_function

  def run(hook, input, env: {})
    stdout, stderr, status = Open3.capture3(env, RUBY, hook, stdin_data: input.to_json)
    Result.new(stdout, stderr, status.exitstatus)
  end
end
