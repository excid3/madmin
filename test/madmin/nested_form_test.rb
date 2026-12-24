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

  test "whitelists unskipped and required params" do
    field = UserResource.attributes[:posts].field
    expected_params = [:title, :metadata, :body, :image, "user_id", "_destroy", "id"]
    assert expected_params.all? { |p| field.to_param[:posts_attributes].include?(p) }
  end
end
