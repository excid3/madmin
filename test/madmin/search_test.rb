require "test_helper"

class SearchTest < ActiveSupport::TestCase
  test "generates query" do
    results = Madmin::Search.new(User.all, UserResource, "chris").run
    assert_equal users(:one), results.first
  end

  test "returns empty relation when no results found" do
    assert_empty Madmin::Search.new(User.all, UserResource, "nothing").run
  end

  test "finds records by their exact primary key" do
    one = Habtm.create!(id: 1, name: "First")
    Habtm.create!(id: 11, name: "Second")

    assert_equal [one], Madmin::Search.new(Habtm.all, HabtmResource, "1").run.to_a
    assert_empty Madmin::Search.new(Habtm.all, HabtmResource, "1abc").run
  end

  test "searches by primary key without searchable fields" do
    one = Numerical.create!(id: 1)
    Numerical.create!(id: 11)

    assert_empty NumericalResource.searchable_attributes
    assert_equal [one], Madmin::Search.new(Numerical.all, NumericalResource, "1").run.to_a
    assert_empty Madmin::Search.new(Numerical.all, NumericalResource, "nothing").run
  end

  if ActiveRecord.version >= Gem::Version.new("7.1")
    test "searches only the searchable fields with a composite primary key" do
      model = Class.new(ActiveRecord::Base) do
        self.table_name = "habtms"
        self.primary_key = ["id", "name"]
      end
      Habtm.create!(id: 1, name: "First")

      assert_equal ["First"], Madmin::Search.new(model.all, HabtmResource, "first").run.map(&:name)
      assert_empty Madmin::Search.new(model.all, HabtmResource, "1").run
    end

    test "ignores the search with a composite primary key and no searchable fields" do
      model = Class.new(ActiveRecord::Base) do
        self.table_name = "numericals"
        self.primary_key = ["id", "decimal"]
      end
      Numerical.create!(id: 1, decimal: 1)

      assert_equal model.count, Madmin::Search.new(model.all, NumericalResource, "nothing").run.count
    end
  end
end
