require "test_helper"

class AuthorizationTest < ActionDispatch::IntegrationTest
  # Bodies for `authorized?`
  def self.only(*actions) = ->(action, record) { actions.include?(action) }

  def self.except(*actions) = ->(action, record) { actions.exclude?(action) }

  setup do
    @user, @other_user = users(:one), users(:two)
    @post = Post.create!(title: "Mine", user: @user)
    @other_post = Post.create!(title: "Theirs", user: @other_user)
  end

  test "asks about each action with its record, or the model without one" do
    asked = []
    with_authorized(->(action, record) { asked << [action, record] }) do
      {
        -> { get madmin_posts_path } => [:index, Post],
        -> { get new_madmin_post_path } => [:create, Post],
        -> { post madmin_posts_path, params: {post: {title: ""}} } => [:create, Post],
        -> { get madmin_post_path(@post) } => [:show, @post],
        -> { get edit_madmin_post_path(@post) } => [:update, @post],
        -> { patch madmin_post_path(@post), params: {post: {body: "Changed"}} } => [:update, @post],
        -> { patch publish_madmin_post_path(@post) } => [:publish, @post],
        -> { delete madmin_post_path(@other_post) } => [:destroy, @other_post]
      }.each do |request, expected|
        asked.clear
        request.call
        assert_equal expected, asked.first
      end
    end
  end

  test "everything is allowed by default, without extra queries" do
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| queries << event.payload[:sql] }
    patch madmin_post_path(@post), params: {post: {user_id: @other_user.id, comment_ids: [comments(:one).id]}}
    assert_redirected_to madmin_post_path(@post)
    assert_equal @other_user, @post.reload.user
    assert_empty queries.grep(/SELECT 1 AS one|\ASELECT \S+\.\S*id\S* FROM/)
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "refuses every action that isn't authorized" do
    with_authorized(->(action, record) { false }) do
      assert_no_difference "Post.count" do
        [
          -> { get madmin_posts_path },
          -> { get madmin_post_path(@post) },
          -> { get new_madmin_post_path },
          -> { post madmin_posts_path, params: {post: {title: "Nope", user_id: @user.id}} },
          -> { get edit_madmin_post_path(@post) },
          -> { patch madmin_post_path(@post), params: {post: {title: "Nope"}} },
          -> { patch publish_madmin_post_path(@post) },
          -> { delete madmin_post_path(@post) }
        ].each do |request|
          request.call
          assert_response :forbidden
          assert_select "h1", "Not authorized"
        end
      end
    end

    assert_equal "Mine", @post.reload.title
    assert_not @post.published?
  end

  test "refuses JSON requests without a page" do
    with_authorized(self.class.except(:index)) do
      get madmin_posts_path(format: :json)
      assert_response :forbidden
      assert_empty response.body
    end
  end

  test "hides the links and buttons for refused actions" do
    with_authorized(self.class.only(:index, :show)) do
      get madmin_posts_path
      assert_select "a[href=?]", madmin_post_path(@post)
      assert_select "a[href=?]", new_madmin_post_path, count: 0
      assert_select "a[href=?]", edit_madmin_post_path(@post), count: 0

      get madmin_post_path(@post)
      assert_select "a[href=?]", edit_madmin_post_path(@post), count: 0
      assert_select "button", text: "Delete", count: 0
    end
  end

  test "decides edit and delete separately and per record" do
    with_authorized(->(action, record) { action != :destroy && !(action == :update && record.title == "Theirs") }) do
      get madmin_posts_path
      assert_select "a[href=?]", edit_madmin_post_path(@post)
      assert_select "a[href=?]", edit_madmin_post_path(@other_post), count: 0

      get madmin_post_path(@post)
      assert_select "a[href=?]", edit_madmin_post_path(@post)
      assert_select "button", text: "Delete", count: 0
    end
  end

  test "leaves resources out of the menu and breadcrumbs" do
    with_authorized(->(action, record) { !(action == :index && record == Post) }) do
      get madmin_post_path(@post)
      assert_select "nav a[href=?]", madmin_users_path
      assert_select "a[href=?]", madmin_posts_path, count: 0
    end
  end

  test "names associated records without a link when they can't be shown" do
    with_authorized(->(action, record) { !(action == :show && record.is_a?(User)) }) do
      get madmin_post_path(@post)
      assert_select "td", text: "Chris Oliver"
      assert_select "a[href=?]", madmin_user_path(@user), count: 0
    end
  end

  test "removing an attachment needs permission to update its record" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    path = madmin_active_storage_attachment_path(@user.avatar.attachment)

    with_authorized(->(action, record) { !(action == :update && record.is_a?(User)) }) do
      get madmin_user_path(@user)
      assert_select "a[data-turbo-method=delete]", count: 0

      delete path
      assert_response :forbidden
      assert @user.reload.avatar.attached?
    end
  end

  test "readonly resources stay readonly" do
    with_readonly(PostResource) do
      with_authorized(->(action, record) { true }) do
        delete madmin_post_path(@post)
        assert_redirected_to madmin_posts_path
        assert Post.exists?(@post.id)
      end
    end
  end

  test "moving or creating an attachment needs permission to update its new record" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    attachment = @user.avatar.attachment
    other_user = @other_user

    with_authorized(->(action, record) { !(action == :update && record == other_user) }) do
      patch madmin_active_storage_attachment_path(attachment), params: {attachment: {record: {value: other_user.to_global_id}}}
      assert_response :forbidden
      assert_equal @user, attachment.reload.record

      assert_no_difference "ActiveStorage::Attachment.count" do
        post madmin_active_storage_attachments_path, params: {attachment: {name: "avatar", blob_id: attachment.blob_id, record: {value: other_user.to_global_id}}}
        assert_response :forbidden
      end
    end
  end

  test "ids and cancel aren't links to pages that are refused" do
    with_authorized(self.class.except(:show)) do
      get madmin_posts_path
      assert_select "a[href=?]", madmin_post_path(@post), text: @post.id.to_s, count: 0
      get edit_madmin_post_path(@post)
      assert_select "a", text: "Cancel", count: 0
    end

    with_authorized(self.class.except(:index)) do
      get new_madmin_post_path
      assert_select "a", text: "Cancel", count: 0
    end
  end

  # accessible_records

  # Only the first user's posts, and only the first user
  def only_mine
    user = @user
    ->(records) do
      case records.klass.name
      when "Post" then records.where(user_id: user.id)
      when "User" then records.where(id: user.id)
      else records
      end
    end
  end

  test "index and search only find accessible records" do
    with_accessible_records(only_mine) do
      get madmin_posts_path(format: :json)
      assert_equal [@post.id], response.parsed_body.pluck("id")

      get madmin_posts_path(format: :json, scope: "recent", q: @other_post.id)
      assert_empty response.parsed_body
    end
  end

  test "other records aren't found" do
    with_accessible_records(only_mine) do
      get madmin_post_path(@post)
      assert_response :success

      assert_not_found { get madmin_post_path(@other_post) }
      assert_not_found { patch madmin_post_path(@other_post), params: {post: {title: "Nope"}} }
      assert_not_found { patch publish_madmin_post_path(@other_post) }
      assert_not_found { delete madmin_post_path(@other_post) }
    end

    assert_equal "Theirs", @other_post.reload.title
  end

  test "selects only offer accessible records" do
    with_accessible_records(only_mine) do
      get new_madmin_comment_path
      assert_select "select[name='comment[user_id]'] option[value=?]", @user.id.to_s
      assert_select "select[name='comment[user_id]'] option[value=?]", @other_user.id.to_s, count: 0
      assert_select "select[name='comment[commentable][value]'] option[value=?]", @post.to_global_id.to_s
      assert_select "select[name='comment[commentable][value]'] option[value=?]", @other_post.to_global_id.to_s, count: 0
    end
  end

  test "prefilling the new form ignores other records" do
    with_accessible_records(only_mine) do
      get new_madmin_comment_path(comment: {user_id: @other_user.id, body: "Prefilled"})
      assert_response :success
      assert_select "select[name='comment[user_id]'] option[value=?]", @other_user.id.to_s, count: 0
      assert_includes response.body, "Prefilled"
    end
  end

  test "refuses to link a belongs_to or polymorphic to another record" do
    with_accessible_records(only_mine) do
      assert_no_difference "Comment.count" do
        post madmin_comments_path, params: {comment: {body: "Hi", user_id: @other_user.id, commentable: {value: @post.to_global_id}}}
        assert_response :unprocessable_entity
        assert_includes response.body, "User is invalid"

        post madmin_comments_path, params: {comment: {body: "Hi", user_id: @user.id, commentable: {value: @other_post.to_global_id}}}
        assert_response :unprocessable_entity
        assert_includes response.body, "Commentable is invalid"
      end

      assert_difference "Comment.count" do
        post madmin_comments_path, params: {comment: {body: "Hi", user_id: @user.id, commentable: {value: @post.to_global_id}}}
      end
    end
  end

  test "refuses to add another record to a has_many" do
    habtm = Habtm.create!(name: "Group", users: [])

    with_accessible_records(only_mine) do
      patch madmin_habtm_path(habtm), params: {habtm: {user_ids: ["", @user.id, @other_user.id]}}
      assert_response :unprocessable_entity
      assert_empty habtm.reload.users

      patch madmin_habtm_path(habtm), params: {habtm: {user_ids: ["", @user.id]}}
      assert_equal [@user], habtm.reload.users
    end
  end

  test "refuses to take another record out of a has_many" do
    comment = Comment.create!(body: "Hi", user: @other_user, commentable: @post)
    nobodys = ->(records) { (records.klass == Comment) ? records.none : records }

    with_accessible_records(nobodys) do
      patch madmin_post_path(@post), params: {post: {comment_ids: [""]}}
      assert_response :unprocessable_entity

      patch madmin_user_path(@user), params: {user: {posts_attributes: {"0" => {id: @post.id, comment_ids: [""]}}}}
      assert_response :unprocessable_entity
    end

    assert Comment.exists?(comment.id)
  end

  test "a refused save changes nothing" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @post)

    with_accessible_records(only_mine) do
      patch madmin_post_path(@post), params: {post: {user_id: @other_user.id, comment_ids: [""]}}
      assert_response :unprocessable_entity
    end

    patch madmin_post_path(@post), params: {post: {title: "", comment_ids: [""]}}
    assert_response :unprocessable_entity
    assert Comment.exists?(comment.id)
  end

  test "attachments of other records can't be changed" do
    @other_user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")

    with_accessible_records(only_mine) do
      delete madmin_active_storage_attachment_path(@other_user.avatar.attachment)
      assert_response :forbidden
    end
    assert @other_user.reload.avatar.attached?
  end

  test "a polymorphic select keeps the current record and narrows arrays" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @other_post)
    field = CommentResource.get_attribute(:commentable).field
    mine = only_mine
    third_post = Post.create!(title: "Third", user: @other_user)

    assert_equal [@other_post, @post], field.options_for_select(comment) { |records| mine.call(records) }

    array_field = Madmin::Fields::Polymorphic.new(attribute_name: :commentable, model: Comment, resource: CommentResource,
      options: ActiveSupport::OrderedOptions.new.merge(collection: -> { [third_post, @post, @user, @other_user] }))
    assert_equal [@other_post, @post, @user], array_field.options_for_select(comment) { |records| mine.call(records) }
    assert_equal [third_post, @post, @user, @other_user], array_field.options_for_select(Comment.new) { |records| records }
  end

  test "keeps links the record already has" do
    comment = Comment.create!(body: "Hi", user: @other_user, commentable: @other_post)
    habtm = Habtm.create!(name: "Group", users: [@other_user])

    with_accessible_records(only_mine) do
      patch madmin_comment_path(comment), params: {comment: {body: "Changed", user_id: @other_user.id, commentable: {value: @other_post.to_global_id}}}
      assert_redirected_to madmin_comment_path(comment)
      assert_equal "Changed", comment.reload.body

      patch madmin_habtm_path(habtm), params: {habtm: {user_ids: ["", @other_user.id, @user.id]}}
      assert_equal [@user, @other_user].sort_by(&:id), habtm.reload.users.sort_by(&:id)
    end
  end

  test "checks the links of nested records" do
    comment = Comment.create!(body: "Hi", user: @other_user, commentable: @other_post)
    only_my_comments = ->(records) { (records.klass == Comment) ? records.where(user_id: 0) : records }

    with_accessible_records(only_my_comments) do
      patch madmin_user_path(@user), params: {user: {posts_attributes: {"0" => {id: @post.id, title: "Changed", comment_ids: ["", comment.id]}}}}
      assert_response :unprocessable_entity
      assert_equal "Mine", @post.reload.title
      assert_equal @other_post, comment.reload.commentable

      patch madmin_user_path(@other_user), params: {user: {posts_attributes: {"0" => {id: @other_post.id, title: "Changed", comment_ids: ["", comment.id]}}}}
      assert_redirected_to madmin_user_path(@other_user)
      assert_equal "Changed", @other_post.reload.title
    end
  end

  private

  # Older Rails versions raise the error in tests instead of rendering the 404
  def assert_not_found
    yield
    assert_response :not_found
  rescue ActiveRecord::RecordNotFound
    pass
  end
end
