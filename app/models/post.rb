class Post < ApplicationRecord
  include PostImages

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
  has_many :post_reviews, dependent: :delete_all, inverse_of: :post
  has_many :post_review_expirations, dependent: :destroy, inverse_of: :post

  enum :status, { draft: 0, scheduled: 1, posting: 2, published: 3, failed: 4, expired: 5 }, default: :draft, validate: true
  enum :publishing_path, { immediate: "immediate", scheduled: "scheduled" }, prefix: true, validate: { allow_nil: true }

  validates :title, presence: true, length: { maximum: MAX_TITLE_LENGTH }
  validates :body, presence: true, length: { maximum: MAX_BODY_LENGTH }
  validates :scheduled_at, presence: true, if: :scheduled?
  validates :publishing_path, presence: true, unless: :draft?
  validate :scheduled_at_in_future, if: -> { scheduled? && (will_save_change_to_scheduled_at? || will_save_change_to_status? || will_save_change_to_requires_review?) }
  validate :assignee_is_member
  validate :frozen_after_publishing, on: :update

  broadcasts_refreshes_to ->(post) { [ post.project, :posts ] }

  before_validation :reset_failed_post_after_edit, if: -> { persisted? && (will_save_change_to_title? || will_save_change_to_body?) && failed? }
  before_validation :normalize_publishing_path
  before_save :clear_error_details_unless_failed
  after_create :record_initial_version
  after_update :record_subsequent_version, if: -> { saved_change_to_title? || saved_change_to_body? }
  after_update :clear_reviews_after_edit, if: -> { saved_change_to_title? || saved_change_to_body? }
  after_save :save_tags

  def tag_list
    @tag_list || tags.map(&:name).join(", ")
  end

  def tag_list=(value)
    @tag_list = value
  end

  def claim_for_publishing!(from: PUBLISHABLE_STATUSES, publishing_path: :immediate)
    path_value = self.class.publishing_paths.fetch(publishing_path.to_s)
    attributes = { status: :posting, publishing_path: path_value, updated_at: Time.current }
    attributes[:scheduled_at] = nil if path_value == "immediate"
    self.class.where(id:, status: from).update_all(attributes) == 1
  end

  def claim_due_for_publishing!(scheduled_at:)
    expired_now = false
    claimed = self.class.transaction do
      next false unless lock_review_state!

      reload
      next false unless scheduled? && self.scheduled_at&.to_i == scheduled_at.to_i && self.scheduled_at <= Time.current

      if requires_review? && !review_publishable?(query: true)
        post_review_expirations.create!(scheduled_at: self.scheduled_at, expired_at: Time.current)
        update!(status: :expired, publishing_path: :scheduled)
        expired_now = true
        false
      else
        claim_for_publishing!(from: %w[scheduled], publishing_path: :scheduled)
      end
    end

    ChatNotifications::Notifier.notify(project: project, event: "review_expired", post: self) if expired_now
    claimed
  end

  def with_review_lock
    self.class.transaction do
      raise ActiveRecord::RecordNotFound unless lock_review_state!

      if self.class.where(id: id, status: %w[posting published]).exists?
        errors.add(:base, :published_frozen)
        raise ActiveRecord::RecordInvalid.new(self)
      end

      yield
    end
  end

  def clear_reviews!
    with_review_lock { clear_reviews_after_edit }
  end

  def review_policy
    PostReviewPolicy.for_project(project)
  end

  def review_gate_state(query: false)
    review_policy.gate_state(**review_counts(query: query))
  end

  def review_publishable?(query: false)
    review_policy.publishable?(**review_counts(query: query))
  end

  def reviewable?
    !posting? && !published?
  end

  def first_ng_review
    post_reviews.select(&:ng?).min_by { |review| [ review.updated_at, review.id ] }
  end

  def review_by(user)
    return nil unless user

    post_reviews.find { |review| review.user_id == user.id }
  end

  def schedule!(at:, by:)
    update!(status: :scheduled, scheduled_at: at, publisher: by, publishing_path: :scheduled, error_code: nil, error_message: nil)
  end

  def cancel_schedule!
    update!(status: :draft, scheduled_at: nil, publisher: nil, publishing_path: nil)
  end

  def resolved_publishing_path(persisted_only: false)
    use_persisted = persisted_only && persisted?
    path = use_persisted ? publishing_path_in_database : publishing_path
    return :scheduled if path == "scheduled"
    return :immediate if path == "immediate"

    current_status = use_persisted ? status_in_database : status
    current_scheduled_at = use_persisted ? scheduled_at_in_database : scheduled_at
    return :scheduled if %w[scheduled expired].include?(current_status.to_s) || current_scheduled_at.present?

    :immediate
  end

  def delivery_flow(persisted_only: false)
    use_persisted = persisted_only && persisted?
    current_status = (use_persisted ? status_in_database : status).to_s
    current_requires_review = use_persisted ? requires_review_in_database : requires_review?
    path = resolved_publishing_path(persisted_only: use_persisted)

    return :immediate if current_status == "draft"
    return :review_scheduled if current_status == "expired"
    return :immediate if path == :immediate
    return :review_scheduled if current_requires_review

    :scheduled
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

  def lock_review_state!
    self.class.where(id: id).update_all("lock_version = lock_version") == 1
  end

  def clear_reviews_after_edit
    post_reviews.delete_all
    post_reviews.reset
  end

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
    self.publishing_path = nil
    self.error_code = nil
    self.error_message = nil
  end

  def normalize_publishing_path
    if draft?
      self.publishing_path = nil
    elsif scheduled? || expired?
      self.publishing_path = :scheduled
    elsif publishing_path.blank?
      self.publishing_path = (scheduled_at.present? || requires_review?) ? :scheduled : :immediate
    end
  end

  def clear_error_details_unless_failed
    return if failed?

    self.error_code = nil
    self.error_message = nil
  end

  def review_counts(query: false)
    if query || !post_reviews.loaded?
      counts = post_reviews.group(:decision).count.transform_keys { |key| PostReview.decisions.key(key) || key.to_s }
      { ok_count: counts.fetch("ok", 0), ng_count: counts.fetch("ng", 0) }
    else
      ok_count = 0
      ng_count = 0
      post_reviews.each do |review|
        ok_count += 1 if review.ok?
        ng_count += 1 if review.ng?
      end
      { ok_count: ok_count, ng_count: ng_count }
    end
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
