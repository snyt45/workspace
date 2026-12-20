class Member
  attr_reader :name, :kind, :loans

  def initialize(name:, kind: :adult)
    @name = name
    @kind = kind
    @loans = []
  end
end
