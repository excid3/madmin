require "test_helper"

class FiltersTest < ActionDispatch::IntegrationTest
  setup do
    @chris = users(:one)
    @other = users(:two)
  end

  test "index shows the filters with a blank row and only filterable columns" do
    get madmin_users_path
    assert_response :success

    assert_select "button[popovertarget=filters]", text: "Filters"
    assert_select "#filters[popover] .filter-rows [data-filter-row]", count: 1
    assert_select "#filters select[name='filters[][column]'] option[value=first_name][data-filter-type=string]"
    assert_select "#filters select[name='filters[][column]'] option[value=ssn]", count: 0
    assert_select "#filters select[name='filters[][column]'] option[value=language]", count: 0
  end

  test "string filters" do
    assert_filtered [@chris], column: "first_name", operator: "contains", value: "hri"
    assert_filtered [@chris], column: "first_name", operator: "eq", value: "Chris"
    assert_filtered [@chris], column: "first_name", operator: "starts_with", value: "Ch"
    assert_filtered [], column: "first_name", operator: "contains", value: "%"

    @chris.update!(token: "abc123")
    @other.update!(token: "")
    assert_filtered [@other], column: "token", operator: "blank"
    assert_filtered [@chris], column: "token", operator: "present"
  end

  test "uuid filters match the uuid as text" do
    skip "UUID columns are PostgreSQL only" unless User.columns_hash["external_id"]&.type == :uuid
    uuid = "8a1b6c2e-4f3d-4e5a-9b7c-0d1e2f3a4b5c"
    @chris.update!(external_id: uuid)

    assert_filtered [@chris], column: "external_id", operator: "contains", value: "4f3d-4E5A"
    assert_filtered [], column: "external_id", operator: "contains", value: "%"
    assert_filtered [@chris], column: "external_id", operator: "starts_with", value: "8a1b"
    assert_filtered [], column: "external_id", operator: "starts_with", value: "4f3d"
    assert_filtered [@chris], column: "external_id", operator: "eq", value: uuid.upcase
    assert_filtered [@chris, @other], column: "external_id", operator: "eq", value: "8a1b6c2e"
    assert_filtered [@other], column: "external_id", operator: "blank"
    assert_filtered [@chris], column: "external_id", operator: "present"
  end

  test "number filters" do
    assert_filtered [@chris], column: "balance", operator: "gt", value: "1000"
    assert_filtered [@chris], column: "balance", operator: "gte", value: "1234.5"
    assert_filtered [], column: "balance", operator: "lt", value: "1234.5"
    assert_filtered [@other], column: "balance", operator: "blank"
  end

  test "boolean filters" do
    assert_filtered [@chris], column: "admin", operator: "true"
    assert_filtered [@other], column: "admin", operator: "false"
  end

  test "date filters" do
    @other.update!(birthday: Date.new(1990, 1, 1))
    assert_filtered [@other], column: "birthday", operator: "eq", value: "1990-01-01"
    assert_filtered [@chris], column: "birthday", operator: "gte", value: "2000-01-01"
    assert_filtered [@other], column: "birthday", operator: "lte", value: "2000-01-01"
  end

  test "datetime filters use the time zone" do
    Time.use_zone("America/Chicago") do
      @chris.update!(created_at: Time.zone.parse("2026-08-15 09:30"))
      @other.update!(created_at: Time.zone.parse("2026-08-15 08:30"))

      assert_filtered [@chris], column: "created_at", operator: "gte", value: "2026-08-15T09:00"
      assert_filtered [@other], column: "created_at", operator: "lte", value: "2026-08-15T09:00"
    end
  end

  test "filters combine with AND, search and scopes" do
    assert_filtered [@chris], {column: "admin", operator: "true"}, {column: "last_name", operator: "eq", value: "Oliver"}
    assert_filtered [], {column: "admin", operator: "true"}, {column: "last_name", operator: "eq", value: "MyString"}

    get madmin_users_path(q: "MyString", filters: [{column: "admin", operator: "false", value: ""}])
    assert_equal [@other.id], listed_ids
  end

  test "ignores unknown columns, operators and blank values" do
    assert_filtered [@chris, @other], column: "ssn", operator: "eq", value: "123-45-6789"
    assert_filtered [@chris, @other], column: "password_digest", operator: "blank"
    assert_filtered [@chris, @other], column: "first_name", operator: "gt", value: "A"
    assert_filtered [@chris, @other], column: "first_name", operator: "contains", value: ""
    assert_filtered [@chris, @other], column: "birthday", operator: "eq", value: "not a date"
  end

  test "active filters show as chips that remove themselves" do
    admin = {column: "admin", operator: "true", value: ""}
    name = {column: "first_name", operator: "contains", value: "Chr"}
    get madmin_users_path(q: "Oliver", filters: [admin, name])

    assert_select ".filters-count", text: "2"
    assert_select ".active-filters .filter-chip", count: 2
    assert_select ".filter-chip", text: /Admin\s+is true/
    assert_select ".filter-chip", text: /First name\s+contains\s+Chr/
    assert_select ".filter-chip a[href=?]", madmin_users_path(q: "Oliver", filters: [name])
    assert_select ".active-filters > a[href=?]", madmin_users_path(q: "Oliver"), text: "Clear filters"

    # The popover shows the active filters as rows
    assert_select "#filters .filter-rows [data-filter-row]", count: 2
    assert_select "#filters .filter-rows input[name='filters[][value]'][value=Chr]"
    assert_select "#filters .filter-rows [data-filter-value][hidden]", count: 1
  end

  test "sort, scope and search keep the filters" do
    filters = [{column: "admin", operator: "true", value: ""}]
    get madmin_users_path(filters: filters)

    assert_select "th a[href=?]", madmin_users_path(sort: "id", direction: "asc", filters: filters)
    assert_select "form.search input[type=hidden][name='filters[][column]'][value=admin]"
  end

  test "links keep the other params and go back to the first page" do
    filters = [{column: "admin", operator: "true", value: ""}]
    get madmin_posts_path(q: "My", scope: "recent", sort: "id", direction: "asc", page: 2, filters: filters)

    # Clearing the search keeps the scope, sort and filters
    assert_select ".header .actions a[href=?]", madmin_posts_path(scope: "recent", sort: "id", direction: "asc", filters: filters)
    assert_select "th a[href=?]", madmin_posts_path(q: "My", scope: "recent", sort: "id", direction: "desc", filters: filters)

    # Searching keeps the scope and sort
    assert_select "form.search input[type=hidden][name=scope][value=recent]"
    assert_select "form.search input[type=hidden][name=sort][value=id]"
    assert_select "form.search input[type=hidden][name=direction][value=asc]"
    assert_select "form.search input[type=hidden][name=page][value='1']"
    assert_select "form.search input[type=hidden][name=q]", count: 0

    # Applying filters keeps the search, scope and sort
    assert_select "#filters input[type=hidden][name=q][value=My]"
    assert_select "#filters input[type=hidden][name=scope][value=recent]"
    assert_select "#filters input[type=hidden][name^=filters]", count: 0
  end

  test "searching keeps params madmin doesn't know about" do
    get madmin_posts_path(account_id: 3, tags: ["a", "b"])

    assert_select "form.search input[type=hidden][name=account_id][value='3']"
    assert_select "form.search input[type=hidden][name='tags[]']", count: 2
    assert_select "#filters input[type=hidden][name=account_id][value='3']"
  end

  test "searching without a scope or sort adds no empty params" do
    get madmin_posts_path

    assert_select "form.search input[type=hidden]", count: 1
    assert_select "form.search input[type=hidden][name=page][value='1']"
  end

  test "submitting the search keeps the scope and sort" do
    old = Post.create!(title: "My old post", user: @chris, created_at: 1.month.ago)
    get madmin_posts_path(scope: "recent", sort: "id", direction: "desc", page: 2)

    fields = css_select("form.search input[name]").to_h { |input| [input["name"], input["value"]] }
    get madmin_posts_path, params: fields.merge("q" => "My")

    assert_response :success
    recent = Post.recent.order(id: :desc)
    assert_select "tbody tr", count: recent.size
    assert_select "tbody tr:first-child a[href=?]", madmin_post_path(recent.first)
    assert_select "tbody a[href=?]", madmin_post_path(old), count: 0
    assert_select ".scopes a.active[href=?]", madmin_posts_path(q: "My", scope: "recent", sort: "id", direction: "desc")
  end

  test "enum filters" do
    draft = Post.create!(title: "Draft", user: @chris, state: :draft)
    published = Post.create!(title: "Published", user: @chris, state: :published)
    stateless = posts(:one, :two)

    assert_posts_filtered [draft], column: "state", operator: "eq", value: "draft"
    assert_select ".filter-chip", text: /State\s+is\s+draft/
    assert_select ".filter-rows select[name='filters[][value]'] option[selected][value=draft]"

    assert_posts_filtered stateless, column: "state", operator: "blank"
    assert_posts_filtered [draft, published], column: "state", operator: "present"
    assert_posts_filtered [draft, published, *stateless], column: "state", operator: "eq", value: "unknown"
  end

  test "belongs_to filters" do
    chris_post = Post.create!(title: "By Chris", user: @chris)
    other_post = Post.create!(title: "By other", user: @other)
    authorless = posts(:one, :two)

    assert_posts_filtered [chris_post], column: "user", operator: "eq", value: @chris.id.to_s
    assert_select ".filter-chip", text: /User\s+is\s+Chris Oliver/
    assert_select ".filter-rows select[data-select-url-value='/madmin/users.json'] option[selected][value='#{@chris.id}']", text: "Chris Oliver"

    assert_posts_filtered authorless, column: "user", operator: "blank"
    assert_posts_filtered [chris_post, other_post], column: "user", operator: "present"
    assert_posts_filtered [], column: "user", operator: "eq", value: "0"

    # Kept for a missing record, so applying another filter doesn't drop this one
    assert_select ".filter-rows select[name='filters[][value]'] option[selected][value='0']"
  end

  test "belongs_to filters only name records from a narrowed relation" do
    field = PostResource.get_attribute(:user).field
    id = @chris.id.to_s

    assert_equal [[id, id]], field.filter_options(id)
    assert_equal [["Chris Oliver", id]], field.filter_options(id) { |users| users.where(admin: true) }
    assert_equal [[id, id]], field.filter_options(id) { |users| users.where(admin: false) }
    assert_empty field.filter_options("")
  end

  test "select filters on a string column count an empty string as empty" do
    choices = Class.new(Madmin::Field) do
      def self.filter_type = :select

      def filter_options(value) = [["ABC", "abc"]]
    end
    resource = Class.new(Madmin::Resource) do
      model User
      attribute :token, field: choices
    end
    @chris.update!(token: "abc")
    @other.update!(token: "")

    blank, present = Madmin::Filter.from_params(resource, [{column: "token", operator: "blank"}, {column: "token", operator: "present"}])
    assert_equal [@other], blank.apply(User.all).to_a
    assert_equal [@chris], present.apply(User.all).to_a
  end

  test "select filters on a boolean column accept false" do
    yes_no = Class.new(Madmin::Field) do
      def self.filter_type = :select

      def filter_options(value) = [["Yes", true], ["No", false]]
    end
    resource = Class.new(Madmin::Resource) do
      model User
      attribute :admin, field: yes_no
    end

    filters = Madmin::Filter.from_params(resource, [{column: "admin", operator: "eq", value: "false"}])
    assert_equal [@other], filters.sole.apply(User.all).to_a
    assert_empty Madmin::Filter.from_params(resource, [{column: "admin", operator: "eq", value: "maybe"}])
  end

  test "each filterable column has a template for its value" do
    get madmin_posts_path
    templates = css_select("#filters template[data-filters-target=value]").map { |template| template["data-column"] }
    assert_equal css_select("#filters .filter-rows select[name='filters[][column]'] option").map { |option| option["value"] }, templates
    assert_select "#filters template[data-column=state] option", text: "archived"
    assert_select "#filters template[data-column=user] select[data-controller=select]"
    assert_select "#filters template[data-column=created_at] input[type=datetime-local]"
  end

  test "polymorphic associations and ones without an index page can't be filtered" do
    get madmin_comments_path
    assert_select "#filters select[name='filters[][column]'] option[value=user]"
    assert_select "#filters select[name='filters[][column]'] option[value=commentable]", count: 0

    # The path helper still exists for the other actions
    UserResource.define_singleton_method(:route?) { |action| action != :index && super(action) }
    refute PostResource.get_attribute(:user).field.filter_type
    UserResource.singleton_class.remove_method(:route?)

    # The index is routed under another name, like `resources :users, as: :members`
    UserResource.define_singleton_method(:index_path) { |*| raise Madmin::MissingRoute }
    refute PostResource.get_attribute(:user).field.filter_type
  ensure
    [:route?, :index_path].each { |name| UserResource.singleton_class.remove_method(name) if UserResource.singleton_methods(false).include?(name) }
  end

  test "filter: false hides a column" do
    get madmin_posts_path
    assert_select "#filters select[name='filters[][column]'] option[value=created_at]"
    assert_select "#filters select[name='filters[][column]'] option[value=comments_count]", count: 0
  end

  private

  def assert_filtered(expected, *filters)
    filters = filters.map { |filter| {value: ""}.merge(filter) }
    get madmin_users_path(filters: filters)
    assert_response :success
    assert_equal expected.map(&:id).sort, listed_ids.sort, "filters: #{filters}"
  end

  def assert_posts_filtered(expected, filter)
    get madmin_posts_path(filters: [{value: ""}.merge(filter)])
    assert_response :success
    assert_equal expected.map(&:title).sort, listed_titles.sort
  end

  # Posts have friendly ids, so their links end with the title
  def listed_titles
    css_select("tbody td.actions a:first-child").map { |link| CGI.unescapeURIComponent(link["href"].split("/").last) }
  end

  def listed_ids
    css_select("tbody td.actions a:first-child").map { |link| link["href"][%r{/users/(\d+)\z}, 1].to_i }
  end
end
