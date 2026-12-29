require "test_helper"

class HiddenPost < ApplicationRecord
  self.table_name = "posts"
  default_scope { where(title: "Nothing has this title") }
end

class SharedTablePost < ApplicationRecord
  self.table_name = "posts"
end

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

  test "filters only name records the user can reach" do
    reachable = @user
    with_accessible_records(->(records) { (records.klass == User) ? records.where(id: reachable.id) : records }) do
      get madmin_posts_path(filters: [{column: "user", operator: "eq", value: @user.id}])
      assert_select ".filter-chip", text: /Chris Oliver/

      get madmin_posts_path(filters: [{column: "user", operator: "eq", value: @other_user.id}])
      assert_select ".filter-chip", text: /User\s+is\s+#{@other_user.id}/
      assert_select "#filters option[selected][value='#{@other_user.id}']", text: @other_user.id.to_s
    end
  end

  test "associations with a refused index aren't offered as filters" do
    with_authorized(->(action, record) { [action, record] != [:index, User] }) do
      get madmin_posts_path
      assert_select "#filters option[value=state]"
      assert_select "#filters option[value=user]", count: 0

      # An active one, from a shared link, stays in the form
      get madmin_posts_path(filters: [{column: "user", operator: "eq", value: @user.id}])
      assert_select "#filters .filter-rows option[selected][value=user]"
    end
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

  test "linking a blob needs permission to update the records it's attached to" do
    [@user, @other_user].each { |user| user.avatar.attach(io: StringIO.new(user.id.to_s), filename: "avatar.txt", content_type: "text/plain") }
    attachment, blob = @user.avatar.attachment, @other_user.avatar.blob
    user, other_user = @user, @other_user

    refused = -> do
      patch madmin_active_storage_attachment_path(attachment), params: {attachment: {blob_id: blob.id}}
      assert_response :forbidden
      assert_not_equal blob, attachment.reload.blob

      assert_no_difference "ActiveStorage::Attachment.count" do
        post madmin_active_storage_attachments_path, params: {attachment: {name: "avatar", blob_id: blob.id, record: {value: user.to_global_id}}}
        assert_response :forbidden
      end
    end

    with_authorized(->(action, record) { !(action == :update && record == other_user) }, &refused)
    with_accessible_records(->(records) { (records.klass == User) ? records.where(id: user.id) : records }, &refused)
  end

  test "an attachment to a deleted model doesn't hide a blob's other owners" do
    [@user, @other_user].each { |user| user.avatar.attach(io: StringIO.new(user.id.to_s), filename: "avatar.txt", content_type: "text/plain") }
    blob, other_user = @other_user.avatar.blob, @other_user
    # The one to the deleted model is found first
    @other_user.avatar.attachment.update_columns(record_type: "DeletedModel")
    ActiveStorage::Attachment.create!(name: "avatar", record: @other_user, blob: blob)

    with_authorized(->(action, record) { !(action == :update && record == other_user) }) do
      patch madmin_active_storage_attachment_path(@user.avatar.attachment), params: {attachment: {blob_id: blob.id}}
      assert_response :forbidden
      patch madmin_active_storage_blob_path(blob), params: {blob: {filename: "nope.txt"}}
      assert_response :forbidden
    end
  end

  test "moving an attachment without an owner asks about its blob's other owners" do
    @other_user.avatar.attach(io: StringIO.new("other"), filename: "other.txt", content_type: "text/plain")
    orphan = ActiveStorage::Attachment.create!(name: "attachments", record: @post, blob: @other_user.avatar.blob)
    orphan.update_columns(record_id: 0)
    other_user = @other_user

    with_authorized(->(action, record) { !(action == :update && record == other_user) }) do
      patch madmin_active_storage_attachment_path(orphan), params: {attachment: {record: {value: @user.to_global_id}}}
      assert_response :forbidden
      assert_equal 0, orphan.reload.record_id

      with_permitted_params(PostResource, attachments_attachment_ids: []) do
        patch madmin_post_path(@post), params: {post: {attachments_attachment_ids: [orphan.id]}}
        assert_response :forbidden
      end
    end
  end

  test "looks up owners that a default scope hides together" do
    posts = Array.new(5) { |i| Post.create!(title: "Post #{i}", user: @user) }
    posts.each do |post|
      post.attachments.attach(io: StringIO.new("a"), filename: "a.txt", content_type: "text/plain")
      post.attachments.first.update_columns(record_type: "HiddenPost")
    end

    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| queries << event.payload[:sql] }
    get madmin_active_storage_attachments_path
    assert_response :success
    # The preload, and one for all those it doesn't find
    assert_operator queries.grep(/FROM \W?posts\W/).size, :<=, 2
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "linking a blob asks about owners that a default scope hides" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    @other_post.attachments.attach(io: StringIO.new("other"), filename: "other.txt", content_type: "text/plain")
    @other_post.attachments.first.update_columns(record_type: "HiddenPost")
    blob_id = @other_post.attachments.first.blob_id

    with_authorized(->(action, record) { !(action == :update && record.is_a?(HiddenPost)) }) do
      patch madmin_active_storage_attachment_path(@user.avatar.attachment), params: {attachment: {blob_id: blob_id}}
      assert_response :forbidden
    end
    with_accessible_records(->(records) { (records.klass == HiddenPost) ? records.none : records }) do
      patch madmin_active_storage_attachment_path(@user.avatar.attachment), params: {attachment: {blob_id: blob_id}}
      assert_response :forbidden
    end
  end

  test "linking a blob asks about owners of different models that share a table" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    @post.attachments.attach(io: StringIO.new("other"), filename: "other.txt", content_type: "text/plain")
    blob = @post.attachments.first.blob
    ActiveStorage::Attachment.create!(name: "attachments", record: @other_post, blob: blob).update_columns(record_type: "SharedTablePost")

    with_authorized(->(action, record) { !(action == :update && record.is_a?(SharedTablePost)) }) do
      patch madmin_active_storage_attachment_path(@user.avatar.attachment), params: {attachment: {blob_id: blob.id}}
      assert_response :forbidden
    end
  end

  test "a missing blob is left for the validations unless blobs are limited" do
    controller = Madmin::PostsController.new
    attachment = ActiveStorage::Attachment.new(name: "avatar", record: @user, blob_id: 0)
    assert_nothing_raised { controller.send(:authorize_changes, attachment) }

    with_accessible_records(->(records) { (records.klass == ActiveStorage::Blob) ? records.where(id: 1) : records }) do
      assert_raises(Madmin::NotAuthorized) { Madmin::PostsController.new.send(:authorize_changes, attachment) }
    end
  end

  test "links blobs of records that can be updated" do
    [@user, @other_user].each { |user| user.avatar.attach(io: StringIO.new(user.id.to_s), filename: "avatar.txt", content_type: "text/plain") }
    attachment, blob = @user.avatar.attachment, @other_user.avatar.blob

    with_authorized(->(action, record) { true }) do
      patch madmin_active_storage_attachment_path(attachment), params: {attachment: {blob_id: blob.id}}
      assert_redirected_to madmin_active_storage_attachment_path(attachment)
      assert_equal blob, attachment.reload.blob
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

  test "prefilling the new form with another record is refused" do
    with_accessible_records(only_mine) do
      get new_madmin_comment_path(comment: {user_id: @other_user.id})
      assert_response :forbidden
      get new_madmin_comment_path(comment: {user_id: @user.id})
      assert_response :success
    end
  end

  test "refuses to link a belongs_to or polymorphic to another record" do
    with_accessible_records(only_mine) do
      assert_no_difference "Comment.count" do
        post madmin_comments_path, params: {comment: {body: "Hi", user_id: @other_user.id, commentable: {value: @post.to_global_id}}}
        assert_response :forbidden

        post madmin_comments_path, params: {comment: {body: "Hi", user_id: @user.id, commentable: {value: @other_post.to_global_id}}}
        assert_response :forbidden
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
      assert_response :forbidden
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
      assert_response :forbidden

      patch madmin_user_path(@user), params: {user: {posts_attributes: {"0" => {id: @post.id, comment_ids: [""]}}}}
      assert_response :forbidden
    end

    assert Comment.exists?(comment.id)
  end

  test "a refused save changes nothing" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @post)

    with_accessible_records(only_mine) do
      patch madmin_post_path(@post), params: {post: {user_id: @other_user.id, comment_ids: [""]}}
      assert_response :forbidden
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
      assert_response :forbidden
      assert_equal "Mine", @post.reload.title
      assert_equal @other_post, comment.reload.commentable

      patch madmin_user_path(@other_user), params: {user: {posts_attributes: {"0" => {id: @other_post.id, title: "Changed", comment_ids: ["", comment.id]}}}}
      assert_redirected_to madmin_user_path(@other_user)
      assert_equal "Changed", @other_post.reload.title
    end
  end

  test "a raw foreign key is checked too" do
    with_accessible_records(only_mine) do
      patch madmin_post_path(@post), params: {post: {user_id: @other_user.id}}
      assert_response :forbidden
      patch madmin_user_path(@user), params: {user: {posts_attributes: {"0" => {id: @post.id, user_id: @other_user.id}}}}
      assert_response :forbidden
    end
    assert_equal @user, @post.reload.user
  end

  test "links in a nested has_one are checked however they are submitted" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @post)

    with_permitted_params(UserResource, latest_post_attributes: [:id, :title, comment_ids: [], comments_attributes: [:id, :user_id]]) do
      with_accessible_records(only_mine) do
        patch madmin_user_path(@user), params: {user: {latest_post_attributes: {comments_attributes: {"0" => {id: comment.id, user_id: @other_user.id}}}}}
        assert_response :forbidden
        assert_equal @user, comment.reload.user
      end

      with_accessible_records(->(records) { (records.klass == Comment) ? records.none : records }) do
        patch madmin_user_path(@user), params: {user: {latest_post_attributes: {comment_ids: [""]}}}
        assert_response :forbidden
        assert Comment.exists?(comment.id)

        patch madmin_user_path(@user), params: {user: {latest_post_attributes: {title: "Changed", comment_ids: [comment.id]}}}
        assert_response :redirect
        assert_equal "Changed", @post.reload.title
      end
    end
  end

  test "replacing a nested has_one needs permission to delete it" do
    profile = @user.create_profile!(bio: "Hello")

    with_authorized(->(action, record) { !(action == :destroy && record.is_a?(User::Profile)) }) do
      patch madmin_user_path(@user), params: {user: {profile_attributes: {bio: "New"}}}
      assert_response :forbidden
    end
    assert_equal profile, @user.reload.profile
  end

  test "nested records need permission of their own" do
    params = {
      create: {"0" => {title: "New"}},
      update: {"0" => {id: @post.id, title: "Changed"}},
      destroy: {"0" => {id: @post.id, _destroy: "1"}}
    }

    params.each do |refused, attributes|
      with_authorized(->(action, record) { !(action == refused && (record == Post || record.is_a?(Post))) }) do
        assert_no_difference "Post.count" do
          patch madmin_user_path(@user), params: {user: {posts_attributes: attributes}}
          assert_response :forbidden
        end
      end
    end
    assert_equal "Mine", @post.reload.title

    assert_difference "Post.count", -1 do
      patch madmin_user_path(@user), params: {user: {posts_attributes: params[:destroy]}}
    end
  end

  test "nested forms leave out records that can't be changed" do
    selector = "input[type=hidden][name^='user[posts_attributes]'][value=?]"

    get edit_madmin_user_path(@user)
    assert_select selector, @post.id.to_s

    with_authorized(->(action, record) { !([:create, :update].include?(action) && (record == Post || record.is_a?(Post))) }) do
      get edit_madmin_user_path(@user)
      assert_response :success
      assert_select selector, @post.id.to_s, count: 0
      assert_select "a", text: "+ Add new", count: 1 # The profile's
    end
  end

  test "emptying a has_many that deletes needs permission to delete" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @post)

    with_authorized(->(action, record) { !(action == :destroy && record.is_a?(Comment)) }) do
      patch madmin_post_path(@post), params: {post: {comment_ids: [""]}}
      assert_response :forbidden
      assert Comment.exists?(comment.id)
    end

    # Only the join record is deleted here
    habtm = Habtm.create!(name: "Group", users: [@user])
    with_authorized(self.class.except(:destroy)) do
      patch madmin_habtm_path(habtm), params: {habtm: {user_ids: [""]}}
      assert_empty habtm.reload.users
    end
  end

  test "blobs and rich texts need permission to update their record" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    @other_user.avatar.attach(io: StringIO.new("other"), filename: "other.txt", content_type: "text/plain")
    @post.update!(body: "Body")
    user = @user

    with_authorized(->(action, record) { !(action == :update && [user, @post].include?(record)) }) do
      patch madmin_active_storage_blob_path(@other_user.avatar.blob), params: {blob: {attachment_ids: [@other_user.avatar.attachment.id, @user.avatar.attachment.id]}}
      assert_response :forbidden
      patch madmin_active_storage_blob_path(@user.avatar.blob), params: {blob: {filename: "nope.txt"}}
      assert_response :forbidden
      get madmin_active_storage_blobs_path
      assert_response :success
      assert_select "a[href=?]", edit_madmin_active_storage_blob_path(@user.avatar.blob), count: 0
      assert_select "a[href=?]", edit_madmin_active_storage_blob_path(@other_user.avatar.blob)
    end

    post = @post
    with_authorized(->(action, record) { !(action == :update && record == post) }) do
      patch madmin_action_text_rich_text_path(@post.rich_text_body), params: {rich_text: {body: "Nope"}}
      assert_response :forbidden
    end

    assert_equal "avatar.txt", @user.reload.avatar.filename.to_s
    assert_equal "Body", @post.reload.body.to_plain_text
  end

  test "an attachment can't move to a readonly resource" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    attachment = @user.avatar.attachment

    with_readonly(PostResource) do
      patch madmin_active_storage_attachment_path(attachment), params: {attachment: {record: {value: @post.to_global_id}}}
      assert_response :forbidden
      assert_equal @user, attachment.reload.record
    end
  end

  test "attachment pages hide edit and delete when their record can't be changed" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    attachment = @user.avatar.attachment

    with_authorized(->(action, record) { !(action == :update && record.is_a?(User)) }) do
      get madmin_active_storage_attachments_path
      assert_select "a[href=?]", edit_madmin_active_storage_attachment_path(attachment), count: 0
      get madmin_active_storage_attachment_path(attachment)
      assert_response :success
      assert_select "a[href=?]", edit_madmin_active_storage_attachment_path(attachment), count: 0
      assert_select "button", text: "Delete", count: 0
    end
  end

  test "subclasses follow the limits of the resource's model" do
    event = CommentEvent.create!
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")

    with_accessible_records(->(records) { (records.klass == Event) ? records.none : records }) do
      patch madmin_active_storage_attachment_path(@user.avatar.attachment), params: {attachment: {record: {value: event.to_global_id}}}
      assert_response :forbidden
    end
  end

  test "selects filter their own options when the index is refused" do
    get new_madmin_comment_path
    assert_select "select[name='comment[user_id]'][data-select-url-value]"

    with_authorized(->(action, record) { !(action == :index && record == User) }) do
      get new_madmin_comment_path
      assert_select "select[name='comment[user_id]']"
      assert_select "select[name='comment[user_id]'][data-select-url-value]", count: 0
    end
  end

  test "names other records without a link, looking them up together" do
    3.times { |i| Comment.create!(body: "Hi", user: User.create!(first_name: "User", last_name: i.to_s, password: "password"), commentable: @post) }
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| queries << event.payload[:sql] }

    with_accessible_records(only_mine) do
      get madmin_comments_path
      assert_response :success
      assert_select "a[href=?]", madmin_user_path(@user)
      assert_select "a[href=?]", madmin_user_path(@other_user), count: 0
      assert_select "td", text: "User 0"
    end
    assert_equal 1, queries.count { |sql| sql.match?(/users\W+\.?\W*id\W+ = .* AND .*users\W+id\W+ IN/) }
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "a nested record with only ids submitted needs permission to update" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @post)
    params = {user: {posts_attributes: {"0" => {id: @post.id, comment_ids: [""]}}}}

    with_authorized(->(action, record) { !(action == :update && record.is_a?(Post)) }) do
      patch madmin_user_path(@user), params: params
      assert_response :forbidden
    end
    with_accessible_records(->(records) { (records.klass == Post) ? records.none : records }) do
      patch madmin_user_path(@user), params: params
      assert_response :forbidden
    end
    assert Comment.exists?(comment.id)
  end

  test "rules see nested records as they are saved" do
    @post.update!(state: :published)

    with_authorized(->(action, record) { !(action == :update && record.is_a?(Post) && record.published?) }) do
      patch madmin_user_path(@user), params: {user: {posts_attributes: {"0" => {id: @post.id, title: "Changed", state: "draft"}}}}
      assert_response :forbidden
      assert_equal "Mine", @post.reload.title
    end

    @post.update!(state: :archived)
    with_authorized(->(action, record) { !(action == :destroy && record.is_a?(Post) && record.archived?) }) do
      patch madmin_user_path(@user), params: {user: {posts_attributes: {"0" => {id: @post.id, state: "draft", _destroy: "1"}}}}
      assert_response :forbidden
      assert Post.exists?(@post.id)
    end
  end

  test "a record submitted twice can't undo what the first allowed" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @other_post)
    keep_comments = ->(action, record) { !(action == :destroy && record.is_a?(Comment)) }

    with_authorized(keep_comments) do
      patch madmin_user_path(@user), params: {user: {posts_attributes: {
        "0" => {id: @post.id, comment_ids: [comment.id]},
        "1" => {id: @post.id, comment_ids: [""]}
      }}}
      assert_response :forbidden
      assert_equal @other_post, comment.reload.commentable
    end

    # The same through another association that has the post
    with_permitted_params(UserResource, posts_attributes: [:id, comment_ids: []], latest_post_attributes: [:id, comment_ids: []]) do
      with_authorized(keep_comments) do
        patch madmin_user_path(@user), params: {user: {posts_attributes: {"0" => {id: @post.id, comment_ids: [comment.id]}}, latest_post_attributes: {comment_ids: [""]}}}
        assert_response :forbidden
        assert Comment.exists?(comment.id)
      end
    end
  end

  test "a record linked by id can't be deleted as a nested one without permission" do
    with_permitted_params(UserResource, {post_ids: [], posts_attributes: [:id, :_destroy]}) do
      with_authorized(->(action, record) { !(action == :destroy && record.is_a?(Post)) }) do
        patch madmin_user_path(@user), params: {user: {post_ids: [@post.id, @other_post.id], posts_attributes: {"0" => {id: @other_post.id, _destroy: "1"}}}}
        assert_response :forbidden
        assert Post.exists?(@other_post.id)
      end
    end
  end

  test "adding or removing a child writes it, so it needs permission to update" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @other_post)

    with_authorized(->(action, record) { !(action == :update && record.is_a?(Comment)) }) do
      patch madmin_post_path(@post), params: {post: {comment_ids: [comment.id]}}
      assert_response :forbidden
      assert_equal @other_post, comment.reload.commentable
    end

    # A join record is written instead
    habtm = Habtm.create!(name: "Group", users: [])
    user = @user
    with_authorized(->(action, record) { !(action == :update && record == user) }) do
      patch madmin_habtm_path(habtm), params: {habtm: {user_ids: [@user.id]}}
      assert_equal [@user], habtm.reload.users
    end
  end

  test "parts of parts need permission to update the record at the top" do
    @post.update!(body: "Body")
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("embed"), filename: "embed.txt")
    embed = ActiveStorage::Attachment.create!(name: "embeds", record: @post.rich_text_body, blob: blob)
    embed.blob.preview_image.attach(io: StringIO.new("preview"), filename: "preview.png", content_type: "image/png")
    preview = embed.blob.reload.preview_image.attachment

    with_authorized(->(action, record) { !(action == :update && record.is_a?(Post)) }) do
      delete madmin_active_storage_attachment_path(embed)
      assert_response :forbidden
      patch madmin_active_storage_blob_path(embed.blob), params: {blob: {filename: "nope.txt"}}
      assert_response :forbidden
      delete madmin_active_storage_attachment_path(preview)
      assert_response :forbidden

      get madmin_active_storage_attachments_path
      assert_select "a", text: "Edit", count: 0
    end
    assert_equal "embed.txt", embed.blob.reload.filename.to_s
  end

  test "creating asks about the class only" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("a"), filename: "a.txt")
    params = {attachment: {name: "avatar", blob_id: blob.id, record: {value: @user.to_global_id}}}

    with_authorized(->(action, record) { (action == :create) ? record == ActiveStorage::Attachment : true }) do
      assert_difference "ActiveStorage::Attachment.count" do
        post madmin_active_storage_attachments_path, params: params
      end
    end
  end

  test "the remove link follows the attachment's own limits" do
    @user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")

    with_accessible_records(->(records) { (records.klass == ActiveStorage::Attachment) ? records.none : records }) do
      get madmin_user_path(@user)
      assert_response :success
      assert_select "a[data-turbo-method=delete]", count: 0
    end
  end

  test "choices for a subclass work with a custom select" do
    event = CommentEvent.create!
    CommentEvent.create!
    rule = ->(records) { (records.klass == Event) ? records.where(id: event.id).select("events.*", "1 AS extra") : records }

    with_accessible_records(rule) do
      controller = Madmin::EventsController.new
      assert_equal [event], controller.send(:accessible_choices, CommentEvent.all).to_a
    end
  end

  test "records a custom field casts to are checked" do
    comment = Comment.create!(body: "Hi", user: @user, commentable: @post)

    with_authorized(->(action, record) { !(action == :destroy && record.is_a?(Comment)) }) do
      controller = Madmin::PostsController.new
      assert_raises(Madmin::NotAuthorized) { controller.send(:authorize_params, @post, {"comments" => []}) }
      assert_nothing_raised { controller.send(:authorize_params, @post, {"comments" => [comment]}) }
    end
  end

  test "editing a belongs_to while switching it checks the new record" do
    controller = Madmin::PostsController.new
    Post.nested_attributes_options = Post.nested_attributes_options.merge(user: {update_only: true})
    user = @user

    with_authorized(->(action, record) { !(action == :update && record == user) }) do
      attributes = {"user_id" => @user.id, "user_attributes" => {"post_ids" => []}}
      assert_raises(Madmin::NotAuthorized) { controller.send(:authorize_params, @other_post, attributes) }
      assert_raises(Madmin::NotAuthorized) { controller.send(:authorize_params, @other_post, attributes.except("user_id").merge("user" => @user)) }

      # The record it's switched from isn't touched
      assert_nothing_raised { controller.send(:authorize_params, @post, {"user_attributes" => {"first_name" => "Changed"}, "user_id" => @other_user.id}) }
    end
  ensure
    Post.nested_attributes_options = Post.nested_attributes_options.except(:user)
  end

  test "two associations to the same model are checked on their own" do
    third_post = Post.create!(title: "Third", user: @other_user)

    with_permitted_params(UserResource, commented_post_ids: [], post_ids: []) do
      # Adding through a join table doesn't make it missing from the other one
      with_authorized(->(action, record) { !([:update, :destroy].include?(action) && record.is_a?(Post)) }) do
        patch madmin_user_path(@user), params: {user: {commented_post_ids: ["", third_post.id], post_ids: ["", @post.id]}}
        assert_redirected_to madmin_user_path(@user)
        assert_equal [third_post], @user.reload.commented_posts.where(id: third_post.id)
        assert_equal @other_user, third_post.reload.user

        # Nor does it allow adding it to the other one
        patch madmin_user_path(@user), params: {user: {commented_post_ids: ["", @other_post.id], post_ids: ["", @post.id, @other_post.id]}}
        assert_response :forbidden
        assert_equal @other_user, @other_post.reload.user
      end
    end
  end

  test "an attachment on its own blob doesn't loop" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("a"), filename: "a.txt")
    ActiveStorage::Attachment.create!(name: "preview_image", record: blob, blob: blob)

    get madmin_active_storage_attachments_path
    assert_response :success
  end

  private

  def with_permitted_params(resource_class, params)
    resource_class.singleton_class.define_method(:permitted_params) { |action = :form| [params] }
    yield
  ensure
    resource_class.singleton_class.remove_method(:permitted_params)
  end

  # Older Rails versions raise the error in tests instead of rendering the 404
  def assert_not_found
    yield
    assert_response :not_found
  rescue ActiveRecord::RecordNotFound
    pass
  end
end
