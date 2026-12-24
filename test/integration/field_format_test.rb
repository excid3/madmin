require "test_helper"

class FieldFormatTest < ActionDispatch::IntegrationTest
  setup { @numerical = numericals(:one) }

  test "formats the value with view helpers on index and show" do
    with_attribute(:float, index: true, format: ->(value) { number_to_percentage(value, precision: 2) }) do
      get madmin_numericals_path
      assert_response :success
      assert_select "tbody td", text: "1.50%", count: Numerical.count

      get madmin_numerical_path(@numerical)
      assert_response :success
      assert_select "td", text: "1.50%", count: 1
    end
  end

  test "leaves the form alone" do
    with_attribute(:float, format: ->(value) { "formatted" }) do
      get edit_madmin_numerical_path(@numerical)
      assert_response :success
      assert_select "input[name=?][value=?]", "numerical[float]", @numerical.float.to_s
      assert_select "body", text: /formatted/, count: 0
    end
  end

  test "passes the record to a lambda that takes it" do
    with_attribute(:float, format: ->(value, record) { "#{value} of ##{record.id}" }) do
      get madmin_numerical_path(@numerical)
      assert_select "td", text: "#{@numerical.float} of ##{@numerical.id}"
    end
  end

  test "can be a proc or a symbol's proc" do
    {proc { |value| "~#{value}" } => "~1.5", :to_i.to_proc => "1"}.each do |format, expected|
      with_attribute(:float, format: format) do
        get madmin_numerical_path(@numerical)
        assert_select "td", text: expected
      end
    end
  end

  test "passes the value to procs that only report a splat, and nothing to ones without arguments" do
    {
      ->(*args) { "splat #{args.first}" } => "splat 1.5",
      (:round.to_proc >> :to_s.to_proc) => "2",
      -> { "fixed" } => "fixed"
    }.each do |format, expected|
      with_attribute(:float, format: format) do
        get madmin_numerical_path(@numerical)
        assert_response :success
        assert_select "td", text: expected
      end
    end
  end

  test "doesn't read the value for a lambda without arguments" do
    unread = Class.new(Madmin::Fields::Float) do
      def value(_record) = raise("The value was read")
    end

    with_attribute(:float, field: unread, format: -> { "fixed" }) do
      get madmin_numerical_path(@numerical)
      assert_response :success
      assert_select "td", text: "fixed"
    end
  end

  test "can be set in the attribute's block" do
    with_attribute(:float, ->(config) { config.format = ->(value) { "#{value}!" } }) do
      get madmin_numerical_path(@numerical)
      assert_select "td", text: "#{@numerical.float}!"
    end
  end

  test "is called with nil when there is no value" do
    @numerical.update_columns(float: nil)

    with_attribute(:float, format: ->(value) { value || "Not set" }) do
      get madmin_numerical_path(@numerical)
      assert_select "td", text: "Not set"
    end
  end

  test "escapes text but not HTML from helpers" do
    with_attribute(:float, format: ->(_value) { "<b>text</b>" }) do
      get madmin_numerical_path(@numerical)
      assert_select "td b", count: 0
      assert_select "td", text: "<b>text</b>"
    end

    with_attribute(:float, format: ->(value) { tag.b(value) }) do
      get madmin_numerical_path(@numerical)
      assert_select "td b", text: @numerical.float.to_s
    end
  end

  test "a format that isn't a proc is left to the field" do
    with_attribute(:float, format: "%.1f") do
      get madmin_numerical_path(@numerical)
      assert_response :success
      assert_select "td", text: @numerical.float.to_s
    end
  end

  private

  def with_attribute(name, block = nil, **options)
    original = NumericalResource.attributes
    NumericalResource.attributes = original.dup
    NumericalResource.attribute(name, **options, &block)
    yield
  ensure
    NumericalResource.attributes = original
  end
end
