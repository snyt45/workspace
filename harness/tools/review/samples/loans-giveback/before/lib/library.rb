require "loan"

class Library
  def lend(member, book, on:)
    loan = Loan.new(book: book, borrowed_on: on)
    member.loans << loan
    loan
  end
end
