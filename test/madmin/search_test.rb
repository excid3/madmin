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
  end
end
