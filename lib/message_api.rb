module MessageApi
  DEFAULT_PLATFORM = "x"
  PROOFREAD_LEVELS = %w[minimal standard rewrite].freeze
  TONES = %w[friendly formal casual enthusiastic].freeze
  WRITING_STYLES = %w[polite plain conversational].freeze
  LENGTHS = %w[short medium long].freeze
  EMOJI_AMOUNTS = %w[none few many].freeze
  OUTPUT_LANGUAGES = %w[ja en].freeze

  HealthResult = Data.define(:status, :service, :version)
  Platform = Data.define(:id, :display_name, :max_length, :length_counting, :max_hashtags, :url_length_counting)
  StylePreset = Data.define(:id, :display_name, :description, :style_parameters, :is_default)
  ConsistencyDetail = Data.define(:kind, :target, :event_field, :event_values, :value_type, :matched_text, :start, :end)
  Warning = Data.define(:kind, :message, :details, :consistency)
  BulletReflection = Data.define(:index, :status)
  Change = Data.define(:before, :after, :start, :end, :kind, :reason)
  ReferenceMessage = Data.define(:method, :body, :candidate_id)
  Candidate = Data.define(:candidate_id, :body, :hashtags, :length, :warnings, :bullet_reflections, :changes)
  GenerationJobResult = Data.define(
    :job_id,
    :parent_job_id,
    :status,
    :message_type,
    :generation_mode,
    :platform,
    :style_parameters,
    :proofread_level,
    :reference_messages,
    :candidates,
    :warnings,
    :error,
    :correlation_id,
    :created_at,
    :updated_at
  )
  CandidateSummary = Data.define(
    :candidate_id,
    :job_id,
    :body,
    :generation_mode,
    :platform,
    :event_name,
    :event_ref,
    :created_at
  )
  CandidatePage = Data.define(:items, :next_cursor)

  DEFAULT_STYLE_PRESETS = [
    StylePreset.new(
      id: "standard",
      display_name: "Standard",
      description: "親しみやすく丁寧な、標準的な文体。",
      style_parameters: {
        "tone" => "friendly",
        "writing_style" => "polite",
        "length" => "medium",
        "emoji_amount" => "few",
        "hashtag_count" => 3,
        "output_language" => "ja"
      }.freeze,
      is_default: true
    ),
    StylePreset.new(
      id: "polite",
      display_name: "Polite",
      description: "かしこまった丁寧な文体。絵文字は使わない。",
      style_parameters: {
        "tone" => "formal",
        "writing_style" => "polite",
        "length" => "medium",
        "emoji_amount" => "none",
        "hashtag_count" => 2,
        "output_language" => "ja"
      }.freeze,
      is_default: false
    ),
    StylePreset.new(
      id: "casual",
      display_name: "Casual",
      description: "くだけた短めの文体。絵文字を多めに使う。",
      style_parameters: {
        "tone" => "casual",
        "writing_style" => "conversational",
        "length" => "short",
        "emoji_amount" => "many",
        "hashtag_count" => 3,
        "output_language" => "ja"
      }.freeze,
      is_default: false
    )
  ].freeze

  class Error < StandardError
    attr_reader :status, :error_code, :retryable, :job_id, :errors, :quota_reset_at, :retry_after

    def initialize(
      message = nil,
      status: nil,
      error_code: "unknown",
      retryable: false,
      job_id: nil,
      errors: [],
      quota_reset_at: nil,
      retry_after: nil
    )
      super(message)
      @status = status
      @error_code = error_code
      @retryable = retryable
      @job_id = job_id
      @errors = Array(errors)
      @quota_reset_at = quota_reset_at
      @retry_after = retry_after
    end

    def retryable?
      @retryable == true
    end
  end

  class ConfigurationError < Error
    def initialize(message = "Message API is not configured")
      super(message, error_code: "not_configured", retryable: false)
    end
  end

  class InvalidRequestError < Error; end
  class AuthenticationError < Error; end
  class ForbiddenError < Error; end
  class NotFoundError < Error; end
  class ConflictError < Error; end
  class PayloadTooLargeError < Error; end
  class UnprocessableEntityError < Error; end
  class RateLimitError < Error; end
  class QuotaExceededError < Error; end
  class TimeoutError < Error; end
  class ServerError < Error; end

  class << self
    def mock_mode?
      return false if Rails.env.production?

      Rails.env.test? || ENV["MESSAGE_API_MOCK_ENABLED"] == "true"
    end

    def client
      return @client if defined?(@client) && @client

      mock_mode? ? MockClient.instance : Client.new
    end

    def client=(custom_client)
      @client = custom_client
    end

    def base_url
      ENV["MESSAGE_API_BASE_URL"].presence || credential_value(:MESSAGE_API_BASE_URL)
    end

    def token
      ENV["MESSAGE_API_TOKEN"].presence || credential_value(:MESSAGE_API_TOKEN)
    end

    def configured?
      return true if defined?(@client) && @client

      mock_mode? || (base_url.present? && token.present?)
    end

    private

    def credential_value(key)
      Rails.application.credentials.dig(:mega, key).presence
    end
  end
end
