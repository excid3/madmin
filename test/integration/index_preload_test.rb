require "test_helper"

# Shares a table with Post without being an STI subclass
class PreloadEntry < ApplicationRecord
  self.table_name = "posts"
  belongs_to :user
end

class CommentableClassField < Madmin::Fields::String
  def self.field_type = "string"

  def index_preload = {commentable: :user}

  def value(record) = record.commentable.class.name
end

class PreloadUser < ApplicationRecord
  self.table_name = "users"
  has_one :profile, class_name: "User::Profile", foreign_key: :user_id
  has_one :profile_user, through: :profile, source: :user
  has_one :latest_post, -> { order(created_at: :desc).limit(1) }, class_name: "Post", foreign_key: :user_id
  has_one :latest_post_user, through: :latest_post, source: :user
  has_one :any_post, through: :profile_user, source: :posts
end

class IndexPreloadTest < ActionDispatch::IntegrationTest
  setup do
    @users = 6.times.map { |i| User.create!(first_name: "User", last_name: i.to_s, password: "password") }
    @posts = @users.map { |user| Post.create!(title: "Post #{user.last_name}", user: user) }
    Comment.delete_all
  end

  test "comments index runs the same number of queries for any number of rows" do
    create_comments(@posts.first(2))
    few = count_queries { get madmin_comments_path }
    assert_select "tbody tr", 2

    create_comments(@posts.last(4))
    many = count_queries { get madmin_comments_path }
    assert_select "tbody tr", 6
    assert_select "tbody a", text: "User 5"

    assert_equal few, many
  end

  test "comments export runs the same number of queries for any number of rows" do
    create_comments(@posts.first(2))
    few = count_queries { get madmin_comments_path(format: :csv) }
    assert_response :success

    create_comments(@posts.last(4))
    many = count_queries { get madmin_comments_path(format: :csv) }
    assert_equal 7, CSV.parse(response.body).size
    assert_includes response.body, "User 5"

    assert_equal few, many
  end

  test "exports that can't be batched preload too" do
    create_comments(@posts)
    batch = Madmin::CommentsController.new.send(:export_batches, Comment.distinct).first
    assert batch.all? { |comment| comment.association(:user).loaded? && comment.association(:commentable).loaded? }
  end

  test "polymorphic columns preload records of different types" do
    create_comments(@posts)
    @users.each { |user| Comment.insert!({body: "On a user", user_id: user.id, commentable_type: "User", commentable_id: user.id, created_at: Time.current, updated_at: Time.current}) }

    queries = capture_queries { get madmin_comments_path }
    assert_response :success
    assert_equal 1, queries.grep(/FROM .posts./).size
    assert_operator queries.grep(/FROM .users./).size, :<=, 2
  end

  test "nested preloads of a polymorphic association keep types that share a table apart" do
    entry = PreloadEntry.find(@posts.first.id)
    Comment.create!(body: "Hi", user: entry.user, commentable: @posts.first)
    Comment.create!(body: "Hi", user: entry.user, commentable: entry)

    original = CommentResource.attributes
    CommentResource.attributes = original.except(:commentable)
    CommentResource.attribute :kind, field: CommentableClassField, index: true
    get madmin_comments_path
    assert_select "tbody td", text: "Post", count: 1
    assert_select "tbody td", text: "PreloadEntry", count: 1
  ensure
    CommentResource.attributes = original
  end

  test "json index doesn't preload" do
    create_comments(@posts)
    queries = capture_queries { get madmin_comments_path(format: :json) }
    assert_response :success
    assert_empty queries.grep(/FROM .(users|posts)./)
  end

  test "single attachment and rich text columns are preloaded, multiple attachments are counted" do
    @posts.each do |post|
      post.update!(body: "Hello #{post.title}")
      post.image.attach(io: StringIO.new("text"), filename: "image.txt", content_type: "text/plain")
      post.attachments.attach(io: StringIO.new("text"), filename: "file.txt", content_type: "text/plain")
    end

    with_index_columns(PostResource, :body, :image, :attachments) do
      queries = capture_queries { get madmin_posts_path }
      assert_response :success
      assert_select "tbody td", text: "image.txt", count: 6
      assert_equal 1, queries.grep(/FROM .action_text_rich_texts./).size
      attachment_queries = queries.grep(/FROM .active_storage_attachments./)
      counts, loads = attachment_queries.partition { |sql| sql.include?("COUNT(") }
      assert_equal css_select("tbody tr").size, counts.size
      assert_equal 1, loads.size
      assert_equal 1, queries.grep(/FROM .active_storage_blobs./).size
    end
  end

  private

  def create_comments(posts)
    posts.each { |post| Comment.create!(body: "Hi", user: post.user, commentable: post) }
  end

  def with_index_columns(resource, *names)
    original = resource.attributes
    resource.attributes = original.dup
    names.each { |name| resource.attribute name, index: true }
    yield
  ensure
    resource.attributes = original
  end

  def capture_queries
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:cached] || payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    queries
  end

  def count_queries(&block) = capture_queries(&block).size
end

class FieldIndexPreloadTest < ActiveSupport::TestCase
  test "resources preload only the associations their index shows" do
    assert_equal [[:user, []], [:commentable, []]], CommentResource.index_preloads
    assert_equal [[:user, []]], PostResource.index_preloads
    assert_empty UserResource.index_preloads
  end

  test "has_one is preloaded unless its scope picks one of many" do
    assert_equal :profile, UserResource.get_attribute(:profile).field.index_preload
    assert_nil UserResource.get_attribute(:latest_post).field.index_preload
  end

  test "has_one through is preloaded unless the chain picks one of many" do
    preloads = [:profile_user, :latest_post_user, :any_post].map do |name|
      Madmin::Fields::HasOne.new(attribute_name: name, model: PreloadUser, resource: nil, options: {}).index_preload
    end
    assert_equal [:profile_user, nil, nil], preloads
  end

  test "has_many and multiple attachments are not preloaded" do
    assert_nil PostResource.get_attribute(:attachments).field.index_preload
    assert_nil UserResource.get_attribute(:comments).field.index_preload
    assert_nil UserResource.get_attribute(:posts).field.index_preload
  end

  test "fields without a matching association are not preloaded" do
    model = Class.new { include ActiveModel::Model }
    [:belongs_to, :polymorphic, :has_one, :attachment, :attachments, :rich_text].each do |type|
      field = Madmin::Resource.field_for_type(type).new(attribute_name: :author, model: model, resource: nil, options: {})
      assert_nil field.index_preload
    end
  end
end
