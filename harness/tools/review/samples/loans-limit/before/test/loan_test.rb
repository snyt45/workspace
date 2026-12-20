require "minitest/autorun"
require "loan"

class LoanTest < Minitest::Test
  def setup
    @loan = Loan.new(book: "B1", borrowed_on: Date.new(2026, 4, 1))
  end

  def test_due_on_is_14_days_after_borrowing
    assert_equal Date.new(2026, 4, 15), @loan.due_on
  end

  def test_overdue_after_due_date
    assert @loan.overdue?(Date.new(2026, 4, 16))
    refute @loan.overdue?(Date.new(2026, 4, 15))
  end

  def test_returned_loan_is_not_overdue
    @loan.return!(Date.new(2026, 4, 20))
    refute @loan.overdue?(Date.new(2026, 4, 30))
  end
end
