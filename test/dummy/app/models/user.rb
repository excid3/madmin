class User < ApplicationRecord
  has_many :connected_accounts, dependent: :restrict_with_exception
  has_many :posts, dependent: :destroy
  has_one :latest_post, -> { order(created_at: :desc) }, class_name: "Post"
  has_one :profile, dependent: :destroy
  has_many :comments, dependent: :destroy
  has_many :commented_posts, through: :comments, source: :commentable, source_type: "Post"
  has_and_belongs_to_many :habtms, join_table: :user_habtms, dependent: :destroy

  has_one_attached :avatar
  has_person_name
  has_secure_password
  has_secure_token

  if Rails.gem_version >= Gem::Version.new("7.0.0.alpha")
    encrypts :ssn
  end

  store :preferences, accessors: [:language, :notifications], coder: JSON
  store_accessor :settings, [:weekly_email, :monthly_newsletter]

  attribute :virtual_attribute, default: "virtual"

  accepts_nested_attributes_for :posts, allow_destroy: true
  accepts_nested_attributes_for :profile, allow_destroy: true
  accepts_nested_attributes_for :latest_post, update_only: true

  def something
    "Something"
  end
end
