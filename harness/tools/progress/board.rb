require "json"
require_relative "stage"

module Progress
  class Board
    def initialize(groups, works)
      @groups = groups
      @works = works
      @by_number = {}
      works.each { @by_number[it.plan_number] ||= it if it.plan_number }
    end

    def json
      JSON.generate({ "version" => 1, "stages" => STAGES, "attention" => READY, "groups" => @groups.map { group(it) }, "others" => others })
    end

    private

    def group(group)
      { "id" => group["id"], "title" => group["title"], "why" => group["why"], "items" => group["items"].map { item(it) } }
    end

    def item(item)
      work = @by_number[item["id"]]
      state = item["done"] ? "done" : work&.active? ? "doing" : "todo"
      shown = { "id" => item["id"], "title" => item["title"], "state" => state }
      work ? shown.merge(place(work), detail(work)) : shown
    end

    def others
      listed = @groups.flat_map { |g| g["items"].map { @by_number[it["id"]] } }.compact
      loose = @works.select(&:active?).reject { |work| listed.any? { it.equal?(work) } }
      loose.map do |work|
        { "title" => work.title.empty? ? work.folder : work.title, "state" => "doing" }
          .merge(place(work), { "id" => work.plan_number }.compact, detail(work))
      end
    end

    def place(work) = { "worktree" => work.folder, "stage" => work.stage }
    def detail(work) = { "purpose" => (work.purpose unless work.purpose.empty?), "at" => work.at }.compact
  end
end
