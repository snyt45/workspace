require "net/http"
require_relative "../../lib/hc"
require_relative "../../lib/failure"

module HcBg
  class UrlWait
    WAIT_SECONDS = 90

    def initialize(name, url)
      @name = name
      @url = url
    end

    def call
      return if answers_within_deadline?
      # 理由: hc read --lines は画面全体に履歴を足して返すので、終わりから20行を取る
      last_output = Hc.call("read", "--lines", "20", @name).lines.last(20).join
      raise Failure, "no answer at #{@url}. last output of its terminal (#{@name}):\n#{last_output}"
    end

    private

    def answers_within_deadline?
      deadline = Time.now + WAIT_SECONDS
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
