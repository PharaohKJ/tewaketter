class PostReviewPolicy
  POLICIES = %i[no_ng require_ok].freeze
  DEFAULT_POLICY = :no_ng

  attr_reader :mode

  def self.for_project(project)
    mode = project.respond_to?(:review_policy) ? project.review_policy : DEFAULT_POLICY
    new(mode)
  end

  def initialize(mode = DEFAULT_POLICY)
    normalized = mode.nil? ? DEFAULT_POLICY : mode.to_sym
    raise ArgumentError, "Unknown review policy: #{mode}" unless POLICIES.include?(normalized)

    @mode = normalized
  end

  def no_ng?
    mode == :no_ng
  end

  def require_ok?
    mode == :require_ok
  end

  def gate_state(ng_count:, ok_count:)
    return :blocked_ng if ng_count.positive?
    return :awaiting_ok if require_ok? && ok_count.zero?

    :ready
  end

  def publishable?(ng_count:, ok_count:)
    gate_state(ng_count: ng_count, ok_count: ok_count) == :ready
  end
end
