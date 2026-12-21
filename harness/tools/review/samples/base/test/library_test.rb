require "minitest/autorun"
require "library"
require "member"

class LibraryTest < Minitest::Test
  def test_lend_adds_a_loan_to_the_member
    member = Member.new(name: "Aki")
    loan = Library.new.lend(member, "B1", on: Date.new(2026, 4, 1))
    assert_equal [loan], member.loans
    assert_equal "B1", loan.book
  end
end
