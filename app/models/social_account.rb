class SocialAccount < ApplicationRecord
  belongs_to :connected_by, class_name: "User", optional: true
  has_many :projects, dependent: :nullify

  enum :provider, { x: 0 }, default: :x, validate: true

  validates :external_uid, :username, presence: true
  normalizes :username, with: ->(username) { username.to_s.strip.delete_prefix("@").downcase }
end
