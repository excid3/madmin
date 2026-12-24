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

  test "searches the listed columns of an associated record" do
    with_searchable_user [:first_name, :last_name] do |resource|
      by_chris = Post.create!(title: "Hello", user: users(:one))
      titled_chris = Post.create!(title: "About Chris", user: users(:two))
      Post.create!(title: "Unrelated", user: users(:two))

      assert_equal [by_chris, titled_chris].sort_by(&:id), Madmin::Search.new(Post.all, resource, "CHRIS").run.sort_by(&:id)
      assert_equal [by_chris], Madmin::Search.new(Post.where(title: "Hello"), resource, "oliver").run.to_a
      assert_empty Madmin::Search.new(Post.all, resource, "nobody").run
    end
  end

  test "searchable: true searches the associated resource's searchable attributes" do
    with_searchable_user true do |resource|
      post = Post.create!(title: "Hello", user: users(:one))
      assert_equal [post], Madmin::Search.new(Post.all, resource, "Oliver").run.to_a
    end
  end

  test "doesn't search associations by default" do
    Post.create!(title: "Hello", user: users(:one))
    assert_empty CommentResource.searchable_associations
    assert_empty Madmin::Search.new(Comment.all, CommentResource, "Oliver").run
  end

  test "searching an association follows its scope" do
    model = Class.new(Post) do
      def self.name = "Post"
      belongs_to :admin_user, -> { select(:id, :first_name).where(admin: true) }, class_name: "User", foreign_key: :user_id
      belongs_to :same_day_user, ->(post) { where(created_at: post.created_at) }, class_name: "User", foreign_key: :user_id
    end
    resource = search_resource(model, :admin_user)
    by_admin = Post.create!(title: "Hello", user: users(:one))
    Post.create!(title: "Hello again", user: users(:two))

    assert_equal [by_admin.id], Madmin::Search.new(model.all, resource, "Oliver").run.map(&:id)
    assert_empty Madmin::Search.new(model.all, resource, users(:two).last_name).run.where.not(user_id: nil)

    error = assert_raises(ArgumentError) { Madmin::Search.new(model.all, search_resource(model, :same_day_user), "Oliver").run }
    assert_match "scope depends on the record", error.message
  end

  test "customized query templates keep searching associations" do
    post = Post.create!(title: "Hello", user: users(:one))
    search = Class.new(Madmin::Search) do
      def query_template = "posts.title = ?"

      def query_values = [query]
    end

    with_searchable_user [:first_name] do |resource|
      assert_equal [post], search.new(Post.all, resource, "Chris").run.to_a
      assert_equal [post], search.new(Post.all, resource, "Hello").run.to_a
    end
  end

  private

  def search_resource(post_model, association)
    Class.new(Madmin::Resource) do
      model post_model
      attribute association, :belongs_to, searchable: [:last_name]
    end
  end

  def with_searchable_user(searchable)
    yield Class.new(PostResource) {
      model Post
      attribute :user, searchable: searchable
    }
  end
end
