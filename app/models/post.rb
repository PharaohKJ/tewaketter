class Post < ApplicationRecord
  MAX_TITLE_LENGTH = 100
  MAX_BODY_LENGTH = 280
  PUBLISHABLE_STATUSES = %w[draft scheduled failed].freeze

  belongs_to :project
  belongs_to :author, class_name: "User", inverse_of: :authored_posts
  belongs_to :assignee, class_name: "User", optional: true, inverse_of: :assigned_posts
  belongs_to :publisher, class_name: "User", optional: true
  has_many :proofreadings, dependent: :destroy
  has_many :versions, -> { order(version_number: :asc) }, class_name: "PostVersion", dependent: :destroy, inverse_of: :post
  has_many :post_tags, dependent: :destroy
  has_many :tags, through: :post_tags

  enum :status, { draft: 0, scheduled: 1, posting: 2, published: 3, failed: 4 }, default: :draft, validate: true

  validates :title, presence: true, length: { maximum: MAX_TITLE_LENGTH }
  validates :body, presence: true, length: { maximum: MAX_BODY_LENGTH }
  validates :scheduled_at, presence: true, if: :scheduled?
  validate :scheduled_at_in_future, if: -> { scheduled? && will_save_change_to_scheduled_at? }
  validate :assignee_is_member
  validate :frozen_after_publishing, on: :update

  broadcasts_refreshes_to ->(post) { [ post.project, :posts ] }

  before_validation :reset_failed_post_after_edit, if: -> { persisted? && (will_save_change_to_title? || will_save_change_to_body?) && failed? }
  after_create :record_initial_version
  after_update :record_subsequent_version, if: -> { saved_change_to_title? || saved_change_to_body? }
  after_save :save_tags

  def tag_list
    @tag_list || tags.map(&:name).join(", ")
  end

  def tag_list=(value)
    @tag_list = value
  end

  def claim_for_publishing!(from: PUBLISHABLE_STATUSES)
    self.class.where(id:, status: from).update_all(status: :posting, updated_at: Time.current) == 1
  end

  def schedule!(at:, by:)
    update!(status: :scheduled, scheduled_at: at, publisher: by, error_code: nil, error_message: nil)
  end

  def cancel_schedule!
    update!(status: :draft, scheduled_at: nil, publisher: nil)
  end

  def mark_published!(at: Time.current, external_post_id: nil, external_post_url: nil)
    update!(
      status: :published,
      posted_at: at,
      scheduled_at: nil,
      external_post_id: external_post_id,
      external_post_url: external_post_url,
      error_code: nil,
      error_message: nil
    )
  end

  def mark_failed!(code:, message:)
    update!(status: :failed, error_code: code, error_message: message, scheduled_at: nil)
  end

  def safe_external_post_url
    return nil if external_post_url.blank?

    uri = URI.parse(external_post_url)
    return external_post_url if uri.is_a?(URI::HTTPS) && %w[x.com twitter.com].include?(uri.host)

    nil
  rescue URI::InvalidURIError
    nil
  end

  private

  def scheduled_at_in_future
    errors.add(:scheduled_at, :future) if scheduled_at.present? && scheduled_at <= Time.current
  end

  def assignee_is_member
    return if assignee.nil? || project&.memberships&.exists?(user: assignee)

    errors.add(:assignee, :member)
  end

  def frozen_after_publishing
    return unless (status_in_database == "posting" || status_in_database == "published") && (will_save_change_to_title? || will_save_change_to_body? || will_save_change_to_project_id?)

    errors.add(:base, :published_frozen)
  end

  def reset_failed_post_after_edit
    self.status = :draft
    self.scheduled_at = nil
    self.error_code = nil
    self.error_message = nil
  end

  def record_initial_version
    editor = Current.user || author
    editor_name = editor&.name.presence || editor&.username || "Unknown"
    versions.create!(
      editor: editor,
      version_number: 1,
      editor_name: editor_name,
      title: title,
      body: body
    )
  end

  def record_subsequent_version
    editor = Current.user || author
    editor_name = editor&.name.presence || editor&.username || "Unknown"
    next_version = (versions.maximum(:version_number) || 0) + 1
    versions.create!(
      editor: editor,
      version_number: next_version,
      editor_name: editor_name,
      title: title,
      body: body
    )
  end

  def save_tags
    return if @tag_list.nil?

    tag_names = @tag_list.to_s.split(/[,\s]+/).map { |name| name.delete_prefix("#").strip }.reject(&:blank?).uniq
    current_tags = tag_names.map do |name|
      project.tags.find_or_create_by!(name: name)
    end
    self.tags = current_tags
  end
end
