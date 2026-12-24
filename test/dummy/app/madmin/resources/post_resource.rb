class PostResource < Madmin::Resource
  # Attributes
  attribute :id, form: false
  attribute :title, field: CustomField
  attribute :comments_count, form: false, filter: false
  attribute :metadata
  attribute :created_at
  attribute :updated_at, form: false
  attribute :body, index: false
  attribute :image, index: false, direct_upload: true
  attribute :attachments, index: false
  attribute :state, index: false # Enum example
  attribute :tags, index: false if Post.columns_hash["tags"].try(:array?) # PostgreSQL only

  attribute :user_id

  # Associations
  attribute :user
  attribute :comments

  # Scopes
  scope :recent

  member_action do
    unless @record.published?
      button_to "Publish", main_app.publish_madmin_post_path(@record), method: :patch, data: { turbo_confirm: "Are you sure?" }, class: "block bg-white hover:bg-gray-100 text-gray-800 font-semibold py-2 px-4 border border-gray-400 rounded shadow"
    end
  end


  member_action do
    unless @record.draft?
      button_to "Draft", main_app.draft_madmin_post_path(@record), method: :patch, data: { turbo_confirm: "Are you sure?" }, class: "block bg-white hover:bg-gray-100 text-gray-800 font-semibold py-2 px-4 border border-gray-400 rounded shadow"
    end
  end

  member_action do
    unless @record.archived?
      button_to "Archive", main_app.archive_madmin_post_path(@record), method: :patch, data: { turbo_confirm: "Are you sure?" }, class: "block bg-white hover:bg-gray-100 text-gray-800 font-semibold py-2 px-4 border border-gray-400 rounded shadow"
    end
  end

  # Rendered on the show page and in each row on the index page
  member_action collection: true do |record|
    link_to "Preview", main_app.madmin_post_path(record), class: "btn btn-secondary"
  end

  collection_action do
    link_to "Export CSV", main_app.madmin_posts_path(format: :csv), class: "btn btn-secondary"
  end

  # Calls bulk_publish in Madmin::PostsController for the records checked on the index
  bulk_action :publish

  # Uncomment this to customize the display name of records in the admin area.
  # def self.display_name(record)
  #   record.name
  # end

  # Uncomment this to customize the default sort column and direction.
  def self.default_sort_column
    "title"
  end

  def self.default_sort_direction
    "asc"
  end
end
