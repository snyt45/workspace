require "net/http"
require_relative "../../lib/hc"
require_relative "failure"

module HcBg
  class UrlWait
    def initialize(name, url, seconds: Integer(ENV.fetch("HC_BG_WAIT_SECONDS", "90")))
      @name = name
      @url = url
      @seconds = seconds
    end

    def call
      return if answers_within_deadline?
      # 理由: hc read --lines は画面全体に履歴を足して返すので、終わりから20行を取る
      last_output = Hc.call("read", "--lines", "20", @name).lines.last(20).join
      raise Failure, "no answer at #{@url}. last output of its terminal (#{@name}):\n#{last_output}"
    end

    private

    def answers_within_deadline?
      deadline = Time.now + @seconds
      while Time.now < deadline
        return true if answers?
        sleep 1
      end
      false
    end

    def answers?
      uri = URI(@url)
      response = Net::HTTP.start(uri.host, uri.port, open_timeout: 30, read_timeout: 30) { |http| http.get(uri.request_uri) }
      response.code.to_i < 400
    rescue StandardError
      false
    end
  end
end
