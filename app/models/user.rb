class User < ApplicationRecord
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :projects, through: :memberships
  has_many :created_projects, class_name: "Project", foreign_key: :creator_id, inverse_of: :creator, dependent: :restrict_with_exception
  has_many :authored_posts, class_name: "Post", foreign_key: :author_id, inverse_of: :author, dependent: :restrict_with_exception
  has_many :assigned_posts, class_name: "Post", foreign_key: :assignee_id, inverse_of: :assignee
  has_many :sent_invitations, class_name: "Invitation", foreign_key: :inviter_id, inverse_of: :inviter

  normalizes :username, with: ->(username) { username.to_s.strip.delete_prefix("@").downcase }

  validates :x_uid, presence: true, uniqueness: true
  validates :username, :name, presence: true
end
