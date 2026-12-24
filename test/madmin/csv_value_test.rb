require "test_helper"

class CsvValueTest < ActiveSupport::TestCase
  Unmapped = Struct.new(:id)

  def csv_value(resource, name, record, type = nil, **options)
    model = resource.model
    resource = Class.new(resource) do
      model model
      attribute name, type, **options
    end
    resource.get_attribute(name).field.csv_value(record)
  end

  test "associations are named or counted" do
    user = users(:one)
    post = Post.create!(title: "Post", user: user)

    assert_equal UserResource.display_name(user), csv_value(PostResource, :user, post)
    assert_nil csv_value(PostResource, :user, Post.new)
    assert_equal PostResource.display_name(post), csv_value(UserResource, :latest_post, user)
    assert_equal user.posts.size, csv_value(UserResource, :posts, user)
  end

  test "records without a resource are named by class and id" do
    comment = Struct.new(:commentable).new(Unmapped.new(5))
    assert_equal "CsvValueTest::Unmapped #5", csv_value(CommentResource, :commentable, comment)
  end

  test "attachments are named or counted" do
    post = Post.create!(title: "Post", user: users(:one))
    assert_nil csv_value(PostResource, :image, post)
    assert_equal 0, csv_value(PostResource, :attachments, post)

    post.image.attach(io: StringIO.new("image"), filename: "image.txt")
    assert_equal "image.txt", csv_value(PostResource, :image, post).to_s
  end

  test "rich text is plain and text isn't truncated" do
    post = Post.create!(title: "a" * 100, body: "<b>Hello</b>", user: users(:one))
    assert_equal "Hello", csv_value(PostResource, :body, post)
    assert_equal "a" * 100, csv_value(PostResource, :title, post, :text)
  end

  test "JSON is written as JSON and arrays as a list" do
    record = Struct.new(:data, :tags).new({"a" => [1]}, ["x", "y"])
    assert_equal '{"a":[1]}', csv_value(PostResource, :data, record, :json)
    assert_equal "x, y", csv_value(PostResource, :tags, record, :array)
  end

  test "currency is a plain number in major units" do
    assert_equal 12.5, csv_value(PostResource, :price, Struct.new(:price).new(1250), :currency, minor_units: true)
  end

  test "models without a table aren't exportable by default" do
    resource = Class.new(Madmin::Resource) { model Class.new { include ActiveModel::Model } }
    assert_not resource.exportable?
    assert PostResource.exportable?
  end
end
