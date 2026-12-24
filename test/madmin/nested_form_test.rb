require "test_helper"

class NestedHasManyTest < ActiveSupport::TestCase
  test "checks for the right field class" do
    field = UserResource.attributes[:posts].field
    field_comment = UserResource.attributes[:comments].field

    # Make sure :posts is a :nested_has_many type
    assert field.instance_of?(Madmin::Fields::NestedHasMany)
    refute field_comment.instance_of?(Madmin::Fields::NestedHasMany)
    assert_equal field.resource, PostResource
  end

  test "skips fields which is skipped in configuration" do
    field = UserResource.attributes[:posts].field

    # Make sure :enum is skipped in the UserResource
    refute field.to_param.values.flatten.include?(:enum)
    assert field.to_param.values.flatten.include?(:body)
  end

  test "skips params that are hashes or named differently from the attribute" do
    posts = UserResource.attributes[:posts].field.to_param[:posts_attributes]
    assert_not posts.any? { |param| param.is_a?(Hash) && param.key?(:attachments) }
    assert posts.any? { |param| param.is_a?(Hash) && param.key?(:comment_ids) }

    assert_not_includes UserResource.attributes[:profile].field.to_param[:profile_attributes], "user_id"
  end

  test "skips a param that only a field hidden from the form shares" do
    field = Madmin::Fields::NestedHasMany.new(attribute_name: :posts, model: User, resource: UserResource,
      options: ActiveSupport::OrderedOptions.new.merge(skip: [:user]))
    assert_includes field.to_param[:posts_attributes], :user_id

    original = PostResource.attributes[:user_id]
    PostResource.attribute :user_id, form: false
    assert_not_includes field.to_param[:posts_attributes].map(&:to_s), "user_id"
  ensure
    PostResource.attributes[:user_id] = original
  end

  test "whitelists unskipped and required params" do
    field = UserResource.attributes[:posts].field
    expected_params = [:title, :metadata, :body, :image, "user_id", "_destroy", "id"]
    assert expected_params.all? { |p| field.to_param[:posts_attributes].include?(p) }
  end
end
