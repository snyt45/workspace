module Guardrails
  Result = Data.define(:kind, :text, :reason) do
    def self.stop(text) = new(:stop, text, nil)
    def self.deny(text, reason) = new(:deny, text, reason)
    def self.permission_deny(message) = new(:permission_deny, message, nil)
    def self.ask(text) = new(:ask, text, nil)
    def self.block(text, reason) = new(:block, text, reason)
    def self.notify(text) = new(:notify, text, nil)
    def self.none = new(:none, nil, nil)
  end
end
