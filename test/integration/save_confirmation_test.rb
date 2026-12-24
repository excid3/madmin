require "test_helper"

class SaveConfirmationTest < ActionDispatch::IntegrationTest
  test "create confirms the record was created" do
    assert_difference "Habtm.count", 1 do
      post madmin_habtms_path, params: {habtm: {name: "Tags"}}
    end

    follow_redirect!
    assert_select ".alert-notice", text: "Habtm was created"
  end

  test "update confirms the record was updated" do
    patch madmin_post_path(posts(:one)), params: {post: {title: "New title"}}

    assert_redirected_to madmin_post_path(posts(:one).reload)
    follow_redirect!
    assert_select ".alert-notice", text: "Post was updated"
  end

  test "a record that fails to save shows no confirmation" do
    patch madmin_post_path(posts(:one)), params: {post: {metadata: "{invalid"}}

    assert_response :unprocessable_entity
    assert_select ".alert-notice", count: 0
  end

  test "every locale translates the confirmations" do
    Madmin::Engine.root.glob("config/locales/*.yml").each do |file|
      locale, translations = YAML.load_file(file).first

      %w[created updated].each do |key|
        assert_includes translations.dig("madmin", "flash", key).to_s, "%{name}", "#{locale} is missing madmin.flash.#{key}"
      end
    end
  end
end
