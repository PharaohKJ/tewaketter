class Project < ApplicationRecord
  belongs_to :creator, class_name: "User", inverse_of: :created_projects
  belongs_to :social_account, optional: true

  has_many :memberships, dependent: :destroy
  has_many :members, through: :memberships, source: :user
  has_many :invitations, dependent: :destroy
  has_many :posts, dependent: :destroy
  has_many :tags, dependent: :destroy

  validates :name, presence: true, length: { maximum: 100 }
  validates :summary, length: { maximum: 500 }, allow_blank: true
  validates :related_url, length: { maximum: 2000 }, allow_blank: true
  validates :hashtags, length: { maximum: 200 }, allow_blank: true
  validate :related_url_format

  scope :active, -> { where(archived_at: nil) }

  after_create :add_creator_as_admin

  def archived? = archived_at.present?
  def admin?(user) = memberships.admin.exists?(user:)
  def member?(user) = memberships.exists?(user:)

  def hashtag_list
    hashtags.to_s.split(/[,\s]+/).map { |tag| tag.start_with?("#") ? tag : "##{tag}" }.reject { |tag| tag == "#" }.uniq
  end

  private

  def related_url_format
    return if related_url.blank?

    uri = URI.parse(related_url)
    errors.add(:related_url, "must be a valid HTTP or HTTPS URL") unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
  rescue URI::InvalidURIError
    errors.add(:related_url, "must be a valid URL")
  end

  def add_creator_as_admin
    memberships.create!(user: creator, role: :admin)
  end
end
