module Guardrails
  Result = Data.define(:kind, :text, :reason) do
    def self.stop(text) = new(:stop, text, nil)
    def self.deny(text, reason) = new(:deny, text, reason)
    def self.ask(text) = new(:ask, text, nil)
    def self.block(text, reason) = new(:block, text, reason)
    def self.context(text, context) = new(:context, text, context)
    def self.notify(text) = new(:notify, text, nil)
    def self.none = new(:none, nil, nil)
  end
end
