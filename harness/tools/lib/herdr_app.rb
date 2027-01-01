require "json"
require "open3"
require_relative "failure"

module HerdrApp
  LEAD_TAB = "lead"

  def self.spaces
    output, status = Open3.capture2("herdr-app", "ls")
    raise Failure, "herdr-app ls failed" unless status.success?
    listing = JSON.parse(output)
    raise Failure, "herdr-app ls has no spaces. Restart herdr-app and try again" unless listing
    listing.fetch("spaces")
  end

  def self.worker_tab_name(space_name) = "workers #{space_name}"
  def self.worker_tab?(tab_name) = tab_name.match?(/\Aworkers\b/)
  def self.lead_tab?(tab_name) = tab_name == LEAD_TAB
end
