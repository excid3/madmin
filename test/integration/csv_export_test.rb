require "test_helper"
require "csv"

class CsvExportTest < ActionDispatch::IntegrationTest
  setup do
    Comment.delete_all
    Post.delete_all
    @user, @other_user = users(:one), users(:two)
    @beta = Post.create!(title: "Beta", user: @user, metadata: {"a" => 1}, created_at: 1.year.ago)
    @alpha = Post.create!(title: "Alpha", user: @other_user)
  end

  def export(path)
    get path
    assert_response :success
    CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true)
  end

  test "exports the index columns in the order of the index" do
    rows = export madmin_posts_path(format: :csv)

    get madmin_posts_path
    assert_equal css_select("thead th").map { |th| th.text.strip }.compact_blank, rows.headers
    assert_equal ["Alpha", "Beta"], rows["Title"]
    assert_equal [@alpha.id.to_s, @beta.id.to_s], rows["Id"]
    assert_equal [UserResource.display_name(@other_user), UserResource.display_name(@user)], rows["User"]
  end

  test "is a UTF-8 download named after the model" do
    @alpha.update!(title: "Ação, \"日本\"")
    get madmin_posts_path(format: :csv)

    assert_equal "text/csv; charset=utf-8", response.headers["Content-Type"]
    assert_includes response.headers["Content-Disposition"], "attachment; filename=\"posts-#{Date.current}.csv\""
    assert response.body.dup.force_encoding("UTF-8").start_with?("\uFEFF")
    assert_equal ["Ação, \"日本\"", "Beta"], export(madmin_posts_path(format: :csv))["Title"].sort
  end

  test "follows the search, scope, filters and sort" do
    assert_equal ["Beta"], export(madmin_posts_path(format: :csv, q: "bet"))["Title"]
    assert_equal ["Alpha"], export(madmin_posts_path(format: :csv, scope: "recent"))["Title"]
    assert_equal ["Beta"], export(madmin_posts_path(format: :csv, filters: [{column: "created_at", operator: "lte", value: 1.month.ago.to_s}]))["Title"]
    assert_equal ["Beta", "Alpha"], export(madmin_posts_path(format: :csv, sort: "title", direction: "desc"))["Title"]
  end

  test "follows association filters" do
    rows = export madmin_posts_path(format: :csv, filters: [{column: "user", operator: "eq", value: @other_user.id}])
    assert_equal ["Alpha"], rows["Title"]
  end

  test "exports every page" do
    titles = Array.new(30) { |i| format("Post %02d", i) }
    titles.shuffle(random: Random.new(1)).each { |title| Post.create!(title: title, user: @user) }

    assert_equal ["Alpha", "Beta", *titles], export(madmin_posts_path(format: :csv, page: 2, per_page: 5))["Title"]
  end

  test "headers only without records" do
    rows = export madmin_posts_path(format: :csv, q: "nothing matches this")
    assert_empty rows
    assert_includes response.body, "Title"
  end

  test "the export link keeps the search and scope, and skips Turbo" do
    get madmin_posts_path(q: "bet", scope: "recent", page: 2)
    assert_select ".actions a[data-turbo=false][href=?]", madmin_posts_path(format: :csv, q: "bet", scope: "recent"), text: "Export CSV"
  end

  test "only exports accessible records" do
    user = @user
    with_accessible_records(->(records) { (records.klass == Post) ? records.where(user_id: user.id) : records }) do
      assert_equal ["Beta"], export(madmin_posts_path(format: :csv))["Title"]
      assert_empty export(madmin_posts_path(format: :csv, q: "Alpha"))
    end
  end

  test "asks whether exporting is authorized" do
    asked = []
    with_authorized(->(action, record) { asked << [action, record] && action != :export }) do
      get madmin_posts_path(format: :csv)
      assert_response :forbidden
      assert_empty response.body
      assert_includes asked, [:export, Post]

      get madmin_posts_path
      assert_response :success
      assert_select "a", text: "Export CSV", count: 0
    end
  end

  test "countless resources don't export unless they say so" do
    with_resource_method(:countless?, true) do
      get madmin_posts_path(format: :csv)
      assert_response :not_acceptable
      get madmin_posts_path
      assert_select "a", text: "Export CSV", count: 0

      with_resource_method(:exportable?, true) do
        assert_equal ["Alpha", "Beta"], export(madmin_posts_path(format: :csv))["Title"]
      end
    end
  end

  test "text that a spreadsheet would run as a formula is escaped" do
    @alpha.update!(title: "=HYPERLINK(\"https://example.com\")")
    @beta.update!(title: "+1-555-0100")
    Post.create!(title: "-1,234.50", user: @user)

    titles = export(madmin_posts_path(format: :csv))["Title"]
    assert_equal ["'=HYPERLINK(\"https://example.com\")", "'+1-555-0100", "-1,234.50"].sort, titles.sort
  end

  test "names polymorphic records" do
    Comment.create!(body: "Hi", user: @user, commentable: @beta)
    row = export(madmin_comments_path(format: :csv)).first
    assert_equal PostResource.display_name(@beta), row["Commentable"]
    assert_equal UserResource.display_name(@user), row["User"]
  end

  test "a customized scoped_resources exports what the index lists, in batches of ids" do
    titles = Array.new(5) { |i| "Post #{i}" }
    titles.each { |title| Post.create!(title: title, user: @user) }
    Comment.create!(body: "One", user: @user, commentable: @beta)
    Comment.create!(body: "Two", user: @user, commentable: @beta)

    {
      "includes" => -> { Post.includes(:user).order(title: :desc) },
      "eager_load" => -> { Post.eager_load(:comments).order(title: :desc) },
      "references" => -> { Post.includes(:user).references(:user).order(title: :desc) },
      "joins" => -> { Post.joins(:user).order(title: :desc) },
      "custom select" => -> { Post.select("posts.*, LOWER(title) AS sort_title").order("sort_title DESC") },
      "limit" => -> { Post.order(title: :desc).limit(7) },
      "array" => -> { Post.order(title: :desc).to_a }
    }.each do |name, collection|
      batches = Madmin::PostsController.new.send(:export_batches, collection.call, size: 2).to_a
      assert_equal [*titles.reverse, "Beta", "Alpha"], batches.flat_map(&:to_a).map(&:title), name
    end

    assert_equal [2, 2, 2, 1], Madmin::PostsController.new.send(:export_batches, Post.all, size: 2).map(&:size)
  end

  test "ties are in the order of the index with a custom select" do
    Post.update_all(title: "Same")
    collection = Post.select("posts.*, LOWER(title) AS sort_title").order(title: :desc)
    controller = Madmin::PostsController.new
    _page, records = controller.send(:paginate, collection)

    assert_equal [@alpha.id, @beta.id], records.map(&:id)
    assert_equal records.map(&:id), controller.send(:export_batches, collection).flat_map(&:to_a).map(&:id)
  end

  test "a field that hides itself from the index isn't exported" do
    field = PostResource.get_attribute(:title).field
    field.define_singleton_method(:visible?) { |action| action != "index" }

    get madmin_posts_path
    assert_select "thead th", text: /Title/, count: 0
    assert_not_includes export(madmin_posts_path(format: :csv)).headers, "Title"
  ensure
    field.singleton_class.remove_method(:visible?)
  end

  test "doesn't count the records or load a page" do
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| queries << event.payload[:sql] }

    export madmin_posts_path(format: :csv)
    assert_empty queries.grep(/COUNT|LIMIT 20/)

    queries.clear
    with_authorized(->(action, record) { action != :export }) { get madmin_posts_path(format: :csv) }
    assert_response :forbidden
    assert_empty queries.grep(/FROM .posts./)
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "follows the Accept header when it lists CSV after an unknown type" do
    headers = {"Accept" => "application/xml, text/csv"}
    get madmin_posts_path, headers: headers
    assert_response :success
    assert_equal "text/csv; charset=utf-8", response.headers["Content-Type"]

    with_authorized(->(action, record) { action != :export }) do
      get madmin_posts_path, headers: headers
      assert_response :forbidden

      get madmin_posts_path, headers: {"Accept" => "text/html, text/csv"}
      assert_response :success
      assert_select "h1", "Posts"
    end
  end

  test "batches stay out of the query cache" do
    cached = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| cached << event.payload[:sql] if event.payload[:cached] }
    Post.cache do
      2.times { Madmin::PostsController.new.send(:export_batches, Post.all).to_a }
    end
    assert_empty cached.grep(/posts.\.\*/)
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  # Comments, because PostgreSQL can't compare the json column of posts
  test "distinct records are exported in one batch" do
    2.times { |i| Comment.create!(body: "Comment #{i}", user: @user, commentable: @beta) }
    batches = Madmin::CommentsController.new.send(:export_batches, Comment.distinct.order(:body), size: 1).to_a
    assert_equal [["Comment 0", "Comment 1"]], batches.map { |batch| batch.map(&:body) }
  end

  test "polymorphic includes are preloaded" do
    Comment.create!(body: "Hi", user: @user, commentable: @beta)
    batch = Madmin::CommentsController.new.send(:export_batches, Comment.includes(:commentable)).first
    assert batch.first.association(:commentable).loaded?
  end

  def with_resource_method(name, value)
    PostResource.define_singleton_method(name) { value }
    yield
  ensure
    PostResource.singleton_class.remove_method(name)
  end
end
