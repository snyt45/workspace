require_relative "../lib/presence"
require_relative "../lib/result"

module Away
  class Cli
    USAGE = "hook - guardrails/away の hook。ユーザーがいない間は、許可の確認を確認の画面の代わりに断る"
    MESSAGE = "The user is away, so this was denied instead of asking. Put it off and continue other work; ask the user when they are back. Do not get the same thing done another way."

    def initialize(hook) = @hook = hook

    def call
      Presence.new(@hook).away? ? Guardrails::Result.permission_deny(MESSAGE) : Guardrails::Result.none
    end
  end
end
