require "date"

class Loan
  LOAN_DAYS = 14

  attr_reader :book, :borrowed_on, :returned_on

  def initialize(book:, borrowed_on:)
    @book = book
    @borrowed_on = borrowed_on
    @returned_on = nil
  end

  def due_on
    borrowed_on + LOAN_DAYS
  end

  def overdue?(today)
    returned_on.nil? && today > due_on
  end

  def return!(today)
    @returned_on = today
  end
end
