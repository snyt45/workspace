require_relative "failure"
require_relative "fact"
require_relative "json_file"

module Evidence
  class Recorder
    def initialize(file, result_file)
      @file = file
      @result_file = result_file
    end

    def call
      raw = JsonFile.read(@file)
      facts = raw["facts"].to_h { [it["id"], Fact.new(it)] }
      results = JsonFile.read(@result_file)
      results.each do |id, result|
        raise Failure, "#{id} is not in #{@file}" unless facts.key?(id)
        facts[id].record(result["verdict"], result.fetch("reason", ""))
      end
      File.write(@file, JSON.pretty_generate(raw) + "\n")
      puts "#{results.size} 件の確認を書き込んだ"
      0
    end
  end
end
