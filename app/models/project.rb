class Project < ApplicationRecord
  belongs_to :creator, class_name: "User", inverse_of: :created_projects
  belongs_to :social_account, optional: true

  has_many :memberships, dependent: :destroy
  has_many :members, through: :memberships, source: :user
  has_many :invitations, dependent: :destroy
  has_many :posts, dependent: :destroy
  has_many :tags, dependent: :destroy

  validates :name, presence: true, length: { maximum: 100 }

  scope :active, -> { where(archived_at: nil) }

  after_create :add_creator_as_admin

  def archived? = archived_at.present?
  def admin?(user) = memberships.admin.exists?(user:)
  def member?(user) = memberships.exists?(user:)

  private

  def add_creator_as_admin
    memberships.create!(user: creator, role: :admin)
  end
end
