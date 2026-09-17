class CategorySerializer
  def initialize(category)
    @category = category
  end

  def as_json(*)
    {
      id: category.id,
      name: category.name,
      auto_approve_limit: category.auto_approve_limit.to_s,
      active: category.active
    }
  end

  private

  attr_reader :category
end
