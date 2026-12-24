require "test_helper"

class FormVisibilityTest < ActionDispatch::IntegrationTest
  test "an attribute hidden from the edit form can't be updated" do
    with_attribute(PostResource, :state, edit: false) do
      get edit_madmin_post_path(posts(:one))
      assert_select "[name='post[state]']", count: 0

      assert_no_changes -> { posts(:one).reload.state } do
        assert_unpermitted(:state) { patch madmin_post_path(posts(:one)), params: {post: {state: "archived"}} }
      end

      get new_madmin_post_path
      assert_select "[name='post[state]']"
      assert_equal "archived", create_post(state: "archived").state
    end
  end

  test "an attribute hidden from the new form can't be set when creating" do
    with_attribute(PostResource, :state, new: false) do
      get new_madmin_post_path
      assert_select "[name='post[state]']", count: 0

      assert_no_difference -> { Post.count } do
        assert_unpermitted(:state) { post madmin_posts_path, params: {post: {title: "Hidden", user_id: users(:one).id, state: "archived"}} }
      end

      patch madmin_post_path(posts(:one)), params: {post: {state: "archived"}}
      assert_equal "archived", posts(:one).reload.state
    end
  end

  test "an attribute shown only on the new form is saved from it" do
    with_attribute(PostResource, :state, form: false, new: true) do
      get new_madmin_post_path
      assert_select "[name='post[state]']"
      assert_equal "archived", create_post(state: "archived").state
      assert_unpermitted(:state) { patch madmin_post_path(posts(:one)), params: {post: {state: "draft"}} }
    end
  end

  test "an attribute shown only on the edit form is saved from it" do
    with_attribute(PostResource, :state, form: false, edit: true) do
      get edit_madmin_post_path(posts(:one))
      assert_select "[name='post[state]']"
      patch madmin_post_path(posts(:one)), params: {post: {state: "archived"}}
      assert_equal "archived", posts(:one).reload.state
    end
  end

  test "nested forms permit the fields they show" do
    user = users(:one)
    nested = user.posts.create!(title: "Nested", state: "draft")

    with_attribute(PostResource, :state, edit: false) do
      get edit_madmin_user_path(user)
      assert_select "[name^='user[posts_attributes]'][name$='[state]']", count: 0
      assert_unpermitted(:state) { patch madmin_user_path(user), params: {user: {posts_attributes: {"0" => {id: nested.id, state: "archived"}}}} }
    end

    with_attribute(PostResource, :state, form: false, edit: true) do
      get edit_madmin_user_path(user)
      assert_select "[name^='user[posts_attributes]'][name$='[state]']"
      patch madmin_user_path(user), params: {user: {posts_attributes: {"0" => {id: nested.id, state: "archived"}}}}
      assert_equal "archived", nested.reload.state
    end
  end

  test "permitted params without an action follow the form option" do
    with_attribute(PostResource, :state, form: false, new: true) do
      assert_not_includes PostResource.permitted_params, :state
    end
  end

  test "permitted_params overrides without an action still work" do
    PostResource.define_singleton_method(:permitted_params) { super() - [:title] }

    get new_madmin_post_path
    assert_response :success
    patch madmin_post_path(posts(:one)), params: {post: {state: "archived"}}
    assert_equal "archived", posts(:one).reload.state
    assert_unpermitted(:title) { patch madmin_post_path(posts(:one)), params: {post: {title: "Changed"}} }

    get edit_madmin_user_path(users(:one))
    patch madmin_user_path(users(:one)), params: {user: {posts_attributes: {"0" => {state: "draft"}}}}
    assert_response :unprocessable_entity
  ensure
    PostResource.singleton_class.remove_method(:permitted_params)
  end

  private

  def with_attribute(resource, name, **options)
    original = resource.attributes
    resource.attributes = original.dup
    resource.attribute name, **options
    yield
  ensure
    resource.attributes = original
  end

  def create_post(**attributes)
    post madmin_posts_path, params: {post: {title: "New post", user_id: users(:one).id, **attributes}}
    assert_response :redirect
    Post.order(:id).last
  end

  # The dummy app raises for unpermitted params. Older Rails versions let the error
  # through to the test, and later versions render it
  def assert_unpermitted(name)
    message = begin
      yield
      assert_response :internal_server_error
      CGI.unescapeHTML(response.body)
    rescue ActionController::UnpermittedParameters => error
      error.message
    end
    assert_match "found unpermitted parameter: :#{name}", message
  end
end
