require "test_helper"

class BulkActionsTest < ActionDispatch::IntegrationTest
  test "index has checkboxes and a button for each action with a route" do
    get madmin_posts_path(scope: "recent")

    assert_select "form#bulk-form input[type=hidden][name=scope][value=recent]"
    assert_select "form#bulk-form button[name=_method]", 2
    assert_select "button[name=_method][value=patch][formaction=?]", bulk_publish_madmin_posts_path, text: "Publish"
    assert_select "button[name=_method][value=delete][formaction=?]", bulk_destroy_madmin_posts_path, text: "Delete"
    assert_select "button[data-confirm=?]", "Publish the selected records (%{count})?"
    assert_select "td.bulk-select input[name='bulk_ids[]'][form=bulk-form]", Post.count
  end

  test "the bar starts hidden" do
    get madmin_posts_path

    assert_select "form#bulk-form[hidden]"
  end

  test "params in the URL can't widen the selection" do
    get "/madmin/posts?bulk_all=1&bulk_ids[]=#{posts(:two).id}&_method=delete&q=My&account=5"

    assert_select "#bulk-form input[name=bulk_all]", 1
    assert_select "#bulk-form input[name=bulk_all][disabled]", 1
    assert_select "#bulk-form input[name='bulk_ids[]']", false
    assert_select "#bulk-form input[name=_method]", false

    # Other params may narrow a custom scoped_resources, so they're kept
    assert_select "#bulk-form input[name=q][value=My]"
    assert_select "#bulk-form input[name=account][value='5']"
  end

  test "returns to the index with its params and nothing else" do
    patch bulk_publish_madmin_posts_path, params: {bulk_ids: [posts(:one).id], account: "5", host: "example.org", authenticity_token: "x"}

    assert_redirected_to "http://www.example.com/madmin/posts?account=5&host=example.org"
  end

  test "selecting everything follows association filters" do
    mine, other = posts(:one), Post.create!(title: "Other", user: User.create!(first_name: "Other", last_name: "User", password: "password"))
    Post.update_all(state: :draft)

    patch bulk_publish_madmin_posts_path, params: {bulk_all: "1", filters: [{column: "user", operator: "eq", value: other.user_id}]}

    assert_predicate other.reload, :published?
    assert_predicate mine.reload, :draft?
  end

  test "counts records marked readonly and carries on" do
    readonly = posts(:one)
    Post.after_find { readonly! if id == readonly.id }

    patch bulk_publish_madmin_posts_path, params: {bulk_ids: Post.ids}

    assert_equal "Updated 1 record", flash[:notice]
    assert_equal "1 record could not be updated", flash[:alert]
  ensure
    Post.reset_callbacks(:find)
  end

  test "models with a composite primary key have no bulk actions" do
    Post.singleton_class.define_method(:primary_key) { ["user_id", "id"] }
    assert_empty PostResource.routed_bulk_actions
  ensure
    Post.singleton_class.remove_method(:primary_key)
  end

  test "index has no checkboxes without a route" do
    get madmin_users_path

    assert_select "form#bulk-form", false
    assert_select ".bulk-select", false
  end

  test "countless resources only select the page" do
    CommentResource.singleton_class.define_method(:countless?) { true }
    get madmin_comments_path(per_page: 1)

    assert_select "td.bulk-select", 1
    assert_select "[data-bulk-target=selectAll]", false
  ensure
    CommentResource.singleton_class.remove_method(:countless?)
  end

  test "runs the controller action on the selected records" do
    patch bulk_publish_madmin_posts_path, params: {bulk_ids: [posts(:one).id], scope: "recent"}

    assert_response :see_other
    assert_redirected_to madmin_posts_path(scope: "recent")
    assert_equal "Updated 1 record", flash[:notice]
    assert_nil flash[:alert]
    assert posts(:one).reload.published?
    assert_not posts(:two).reload.published?
  end

  test "counts records that can't be saved" do
    posts(:one).update_column(:title, "")

    patch bulk_publish_madmin_posts_path, params: {bulk_ids: Post.ids}

    assert_equal "Updated 1 record", flash[:notice]
    assert_equal "1 record could not be updated", flash[:alert]
  end

  test "deletes the selected records" do
    assert_difference "Post.count", -1 do
      delete bulk_destroy_madmin_posts_path, params: {bulk_ids: [posts(:one).id]}
    end

    assert_equal "Deleted 1 record", flash[:notice]
    assert Post.exists?(posts(:two).id)
  end

  test "does nothing without ids" do
    assert_no_difference "Post.count" do
      delete bulk_destroy_madmin_posts_path
    end

    assert_redirected_to madmin_posts_path
    assert_nil flash[:alert]
  end

  test "all covers every record matching the search" do
    other = Comment.create!(body: "Unrelated", user: users(:one), commentable: posts(:one))

    assert_difference "Comment.count", -2 do
      delete bulk_destroy_madmin_comments_path, params: {bulk_all: 1, q: "MyText"}
    end

    assert_redirected_to madmin_comments_path(q: "MyText")
    assert_equal "Deleted 2 records", flash[:notice]
    assert Comment.exists?(other.id)
  end

  test "all covers every record matching the filters" do
    Comment.create!(body: "Unrelated", user: users(:one), commentable: posts(:one))
    filters = [{column: "body", operator: "eq", value: "Unrelated"}]

    delete bulk_destroy_madmin_comments_path, params: {bulk_all: 1, filters: filters}

    assert_redirected_to madmin_comments_path(filters: filters)
    assert_equal comments(:one, :two).sort_by(&:id), Comment.order(:id).to_a
  end

  test "ids outside the index's search are left alone" do
    delete bulk_destroy_madmin_comments_path, params: {bulk_ids: Comment.ids, q: comments(:one).id}

    assert_equal [comments(:two)], Comment.all.to_a
    assert_equal "1 record could not be deleted", flash[:alert]
  end

  test "skips records that can't be deleted and reports them" do
    posts(:one).published!

    assert_difference "Post.count", -1 do
      delete bulk_destroy_madmin_posts_path, params: {bulk_ids: Post.ids}
    end

    assert_equal "Deleted 1 record", flash[:notice]
    assert_equal "1 record could not be deleted", flash[:alert]
    assert Post.exists?(posts(:one).id)
  end

  test "readonly resources offer no delete and refuse it" do
    with_readonly(PostResource) do
      get madmin_posts_path
      assert_select "button[formaction=?]", bulk_destroy_madmin_posts_path, count: 0

      assert_no_difference "Post.count" do
        delete bulk_destroy_madmin_posts_path, params: {bulk_ids: Post.ids}
      end
      assert_equal "Post is read-only", flash[:alert]
    end
  end

  test "asks about each record and skips the refused ones" do
    allowed = posts(:one)
    asked = []
    rule = ->(action, record) do
      asked << [action, record] if [:publish, :bulk_publish].include?(action)
      action != :publish || record == allowed
    end

    with_authorized(rule) do
      patch bulk_publish_madmin_posts_path, params: {bulk_ids: Post.ids}
    end

    assert_equal Post.all.map { |post| [:publish, post] }.to_set, asked.to_set
    assert_equal "Updated 1 record", flash[:notice]
    assert_equal "1 record could not be updated", flash[:alert]
    assert_not posts(:two).reload.published?
  end

  test "deleting attachments needs their record to be updatable and in reach" do
    user = users(:one)
    user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    request = -> { delete bulk_destroy_madmin_active_storage_attachments_path, params: {bulk_ids: [user.avatar.attachment.id]} }

    with_authorized(->(action, record) { !(action == :update && record.is_a?(User)) }) { request.call }
    assert_equal "1 record could not be deleted", flash[:alert]

    with_accessible_records(->(records) { (records.klass == User) ? records.none : records }) { request.call }
    assert_equal "1 record could not be deleted", flash[:alert]
    assert user.reload.avatar.attached?

    request.call
    assert_equal "Deleted 1 record", flash[:notice]
  end

  test "attachments whose record is gone are still listed" do
    user = users(:one)
    user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    user.avatar.attachment.update_column(:record_id, 0)

    get madmin_active_storage_attachments_path
    assert_select "td.bulk-select", 1
  end

  test "custom bulk actions still run on readonly resources" do
    with_readonly(PostResource) do
      get madmin_posts_path
      assert_select "button[formaction=?]", bulk_publish_madmin_posts_path

      patch bulk_publish_madmin_posts_path, params: {bulk_ids: [posts(:one).id]}
      assert posts(:one).reload.published?
    end
  end

  test "only 1 selects everything" do
    assert_no_difference "Post.count" do
      delete bulk_destroy_madmin_posts_path, params: {bulk_all: 0}
      delete bulk_destroy_madmin_posts_path, params: {all: 1}
    end
  end

  test "all works when scoped_resources includes a polymorphic association" do
    with_comments_scope(-> { super().includes(:commentable) }) do
      assert_difference "Comment.count", -2 do
        delete bulk_destroy_madmin_comments_path, params: {bulk_all: 1}
      end
    end
  end

  test "all keeps includes the query depends on" do
    with_comments_scope(-> { super().includes(:user).where(users: {first_name: "Chris"}) }) do
      assert_difference "Comment.count", -1 do
        delete bulk_destroy_madmin_comments_path, params: {bulk_all: 1}
      end
    end
  end

  test "counts records changed by someone else and carries on" do
    stale = posts(:one)
    Post.before_update { raise ActiveRecord::StaleObjectError.new(self, "update") if id == stale.id }

    patch bulk_publish_madmin_posts_path, params: {bulk_ids: Post.ids}

    assert_equal "Updated 1 record", flash[:notice]
    assert_equal "1 record could not be updated", flash[:alert]
  ensure
    Post.skip_callback(:update, :before, Post._update_callbacks.to_a.last.filter)
  end

  test "attachments whose record has no resource can be listed and deleted" do
    user = users(:one)
    user.avatar.attach(io: StringIO.new("avatar"), filename: "avatar.txt", content_type: "text/plain")
    original = Madmin.method(:resource_for)
    Madmin.define_singleton_method(:resource_for) { |object| object.is_a?(User) ? raise(Madmin::MissingResource) : original.call(object) }

    assert_not ActiveStorage::AttachmentResource.readonly_for?(user.avatar.attachment)
    delete bulk_destroy_madmin_active_storage_attachments_path, params: {bulk_ids: [user.avatar.attachment.id]}
    assert_equal "Deleted 1 record", flash[:notice]
  ensure
    Madmin.define_singleton_method(:resource_for, original)
  end

  test "hides actions refused for every record on the page" do
    with_authorized(->(action, record) { action != :destroy }) do
      get madmin_posts_path
      assert_select "form#bulk-form button[name=_method]", text: "Publish"
      assert_select "form#bulk-form button[name=_method]", text: "Delete", count: 0

      get madmin_comments_path
      assert_select ".bulk-select", false
    end
  end

  test "is refused along with the index" do
    with_authorized(->(action, record) { action != :index }) do
      assert_no_difference "Post.count" do
        delete bulk_destroy_madmin_posts_path, params: {bulk_ids: Post.ids}
      end
      assert_response :forbidden
    end
  end

  test "never reaches records outside accessible_records" do
    mine = posts(:one)

    with_accessible_records(->(records) { (records.klass == Post) ? records.where(id: mine.id) : records }) do
      patch bulk_publish_madmin_posts_path, params: {bulk_ids: Post.ids}
      assert_equal "1 record could not be updated", flash[:alert]
      assert_not posts(:two).reload.published?

      patch bulk_publish_madmin_posts_path, params: {bulk_all: 1}
      assert_not posts(:two).reload.published?
    end

    assert mine.reload.published?
  end

  test "the form's token works for each button's URL" do
    ActionController::Base.allow_forgery_protection = true
    get madmin_posts_path
    token = css_select("#bulk-form input[name=authenticity_token]").first["value"]

    post bulk_publish_madmin_posts_path, params: {_method: "patch", authenticity_token: token, bulk_ids: [posts(:one).id]}
    assert posts(:one).reload.published?
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "labels and confirmations can be translated" do
    I18n.backend.store_translations(:en, madmin: {bulk_actions: {post: {publish: "Put online"}}})

    assert_equal "Put online", PostResource.bulk_action_label(:publish)
    assert_equal "Put online the selected records (%{count})?", PostResource.bulk_action_confirmation(:publish)
  ensure
    I18n.reload!
  end

  test "resources don't share bulk actions" do
    assert_includes PostResource.bulk_actions, :publish
    assert_equal [:destroy], CommentResource.bulk_actions
  end

  private

  # Overrides `scoped_resources` for comments, as an app would in its controller
  def with_comments_scope(body)
    Madmin::CommentsController.define_method(:scoped_resources, &body)
    yield
  ensure
    Madmin::CommentsController.remove_method(:scoped_resources)
  end
end
