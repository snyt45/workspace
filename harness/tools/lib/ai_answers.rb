module AiAnswers
  TEXT = { type: "string" }
  WHOLE = { type: "integer" }
  YES_NO = { type: "boolean" }

  def self.record(**fields) = { type: "object", properties: fields, required: fields.keys }

  def self.list_of(name, **fields) = record(name => { type: "array", items: record(**fields) })

  FINDINGS = list_of(:findings, file: TEXT, line: WHOLE, text: TEXT)
  DECISIONS = list_of(:decisions, finding: TEXT, scene: TEXT, trace: { type: "array", items: record(file: TEXT, line: WHOLE, quote: TEXT) }, reason: TEXT, required: YES_NO)
  BY_ROLE = { first: FINDINGS, adversarial: FINDINGS, confirm: DECISIONS }
  PLAN_FINDINGS = list_of(:findings, place: TEXT, text: TEXT, required: YES_NO, reason: TEXT, evidence: TEXT)
  PLAN_ROUND = record(**PLAN_FINDINGS[:properties], previous: { type: "array", items: record(finding: TEXT, fixed: YES_NO, reason: TEXT) })
  MATCHES = list_of(:matches, finding: TEXT, row: { type: %w[string null] })
end
