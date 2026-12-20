require "json"
require "net/http"
require "openssl"
require "securerandom"
require "time"
require "uri"

module MessageApi
  class Client
    DEFAULT_OPEN_TIMEOUT = 10
    DEFAULT_READ_TIMEOUT = 60
    DEFAULT_MAX_ATTEMPTS = 3
    MAX_RETRY_WAIT_SECONDS = 10

    NETWORK_ERRORS = [
      SocketError,
      EOFError,
      SystemCallError,
      IOError,
      OpenSSL::SSL::SSLError
    ].freeze

    TIMEOUT_ERRORS = [
      Net::OpenTimeout,
      Net::ReadTimeout,
      Timeout::Error
    ].freeze

    def initialize(
      base_url: MessageApi.base_url,
      token: MessageApi.token,
      open_timeout: DEFAULT_OPEN_TIMEOUT,
      read_timeout: DEFAULT_READ_TIMEOUT,
      max_attempts: DEFAULT_MAX_ATTEMPTS,
      sleeper: Kernel.method(:sleep)
    )
      @base_url = base_url.to_s.strip.chomp("/")
      @token = token.to_s
      @open_timeout = open_timeout
      @read_timeout = read_timeout
      @max_attempts = [ max_attempts.to_i, 1 ].max
      @sleeper = sleeper
    end

    def health
      payload = request_json(:get, "/health", authenticate: false)
      ResponseParser.parse_health(payload)
    end

    def platforms
      payload = request_json(:get, "/v1/platforms")
      ResponseParser.parse_platforms(payload)
    end

    def style_presets
      payload = request_json(:get, "/v1/style-presets")
      ResponseParser.parse_style_presets(payload)
    end

    def create_generation_job(
      owner_id:,
      generation_mode:,
      platform: MessageApi::DEFAULT_PLATFORM,
      event_info: nil,
      bullet_points: nil,
      draft_message: nil,
      proofread_level: nil,
      candidate_count: nil,
      style_preset_id: nil,
      style_parameters: nil,
      style_instruction: nil,
      reference_messages: nil,
      idempotency_key: nil,
      correlation_id: nil
    )
      key = idempotency_key.presence || SecureRandom.uuid
      body = {
        owner_id: owner_id,
        idempotency_key: key,
        correlation_id: correlation_id,
        generation_mode: generation_mode,
        platform: platform,
        event_info: compact_hash(event_info),
        bullet_points: bullet_points,
        draft_message: draft_message,
        proofread_level: proofread_level,
        candidate_count: candidate_count,
        style_preset_id: style_preset_id,
        style_parameters: compact_hash(style_parameters),
        style_instruction: style_instruction,
        reference_messages: reference_messages
      }.compact

      payload = request_json(:post, "/v1/generation-jobs", body: body)
      ResponseParser.parse_generation_job(payload)
    end

    def generate(
      owner_id:,
      event_info:,
      platform: MessageApi::DEFAULT_PLATFORM,
      candidate_count: nil,
      style_preset_id: nil,
      style_parameters: nil,
      style_instruction: nil,
      reference_messages: nil,
      idempotency_key: nil,
      correlation_id: nil
    )
      create_generation_job(
        owner_id: owner_id,
        generation_mode: "generate",
        platform: platform,
        event_info: event_info,
        candidate_count: candidate_count,
        style_preset_id: style_preset_id,
        style_parameters: style_parameters,
        style_instruction: style_instruction,
        reference_messages: reference_messages,
        idempotency_key: idempotency_key,
        correlation_id: correlation_id
      )
    end

    def generate_from_bullets(
      owner_id:,
      bullet_points:,
      platform: MessageApi::DEFAULT_PLATFORM,
      event_info: nil,
      candidate_count: nil,
      style_preset_id: nil,
      style_parameters: nil,
      style_instruction: nil,
      reference_messages: nil,
      idempotency_key: nil,
      correlation_id: nil
    )
      create_generation_job(
        owner_id: owner_id,
        generation_mode: "from_bullets",
        platform: platform,
        bullet_points: bullet_points,
        event_info: event_info,
        candidate_count: candidate_count,
        style_preset_id: style_preset_id,
        style_parameters: style_parameters,
        style_instruction: style_instruction,
        reference_messages: reference_messages,
        idempotency_key: idempotency_key,
        correlation_id: correlation_id
      )
    end

    def proofread(
      owner_id:,
      draft_message:,
      platform: MessageApi::DEFAULT_PLATFORM,
      proofread_level: nil,
      event_info: nil,
      style_preset_id: nil,
      style_parameters: nil,
      style_instruction: nil,
      reference_messages: nil,
      idempotency_key: nil,
      correlation_id: nil
    )
      create_generation_job(
        owner_id: owner_id,
        generation_mode: "proofread",
        platform: platform,
        draft_message: draft_message,
        proofread_level: proofread_level,
        event_info: event_info,
        style_preset_id: style_preset_id,
        style_parameters: style_parameters,
        style_instruction: style_instruction,
        reference_messages: reference_messages,
        idempotency_key: idempotency_key,
        correlation_id: correlation_id
      )
    end

    def regenerate(
      job_id:,
      owner_id:,
      additional_instruction:,
      candidate_id: nil,
      candidate_count: nil,
      style_parameters: nil,
      reference_messages: nil,
      idempotency_key: nil,
      correlation_id: nil
    )
      key = idempotency_key.presence || SecureRandom.uuid
      body = {
        owner_id: owner_id,
        idempotency_key: key,
        correlation_id: correlation_id,
        additional_instruction: additional_instruction,
        candidate_id: candidate_id,
        candidate_count: candidate_count,
        style_parameters: compact_hash(style_parameters),
        reference_messages: reference_messages
      }.compact

      encoded_job_id = URI.encode_uri_component(job_id.to_s)
      payload = request_json(:post, "/v1/generation-jobs/#{encoded_job_id}/regenerations", body: body)
      ResponseParser.parse_generation_job(payload)
    end

    def generation_job(job_id)
      encoded_job_id = URI.encode_uri_component(job_id.to_s)
      payload = request_json(:get, "/v1/generation-jobs/#{encoded_job_id}")
      ResponseParser.parse_generation_job(payload)
    end

    def list_candidates(
      owner_id:,
      platform: nil,
      event_ref: nil,
      created_from: nil,
      created_to: nil,
      keyword: nil,
      limit: nil,
      cursor: nil
    )
      query = URI.encode_www_form({
        owner_id: owner_id,
        platform: platform,
        event_ref: event_ref,
        created_from: created_from,
        created_to: created_to,
        keyword: keyword,
        limit: limit,
        cursor: cursor
      }.compact)

      payload = request_json(:get, "/v1/candidates?#{query}")
      ResponseParser.parse_candidate_page(payload)
    end

    def candidate(candidate_id)
      encoded_id = URI.encode_uri_component(candidate_id.to_s)
      payload = request_json(:get, "/v1/candidates/#{encoded_id}")
      ResponseParser.parse_candidate(payload)
    end

    private

    def request_json(verb, path, body: nil, authenticate: true)
      ensure_configured!(authenticate: authenticate)
      uri = build_uri(path)
      attempt = 0

      loop do
        attempt += 1
        begin
          response = perform_http_request(verb, uri, body: body, authenticate: authenticate)
        rescue *TIMEOUT_ERRORS => error
          raise TimeoutError.new("Message API request timed out: #{error.message}", error_code: "timeout", retryable: true) if attempt >= @max_attempts

          wait_before_retry(attempt)
          next
        rescue *NETWORK_ERRORS => error
          raise ServerError.new("Message API connection error: #{error.message}", error_code: "connection_error", retryable: true) if attempt >= @max_attempts

          wait_before_retry(attempt)
          next
        end

        status = response.code.to_i
        payload = parse_json(response.body)

        if status >= 200 && status < 300 && status != 202
          return payload
        end

        retry_after = parse_retry_after(response["retry-after"])
        retryable = status == 202 || (payload.is_a?(Hash) && payload["retryable"] == true)

        if retryable && attempt < @max_attempts
          wait_before_retry(attempt, retry_after: retry_after)
          next
        end

        raise build_api_error(status: status, payload: payload, retry_after: retry_after)
      end
    end

    def ensure_configured!(authenticate:)
      raise ConfigurationError, "MESSAGE_API_BASE_URL is not configured" if @base_url.blank?
      raise ConfigurationError, "MESSAGE_API_TOKEN is not configured" if authenticate && @token.blank?
    end

    def build_uri(path)
      uri = URI.parse("#{@base_url}#{path}")
      unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
        raise ConfigurationError, "MESSAGE_API_BASE_URL must be an HTTP or HTTPS URL"
      end

      uri
    rescue URI::InvalidURIError => error
      raise ConfigurationError, "Invalid MESSAGE_API_BASE_URL: #{error.message}"
    end

    def perform_http_request(verb, uri, body:, authenticate:)
      request_class = {
        get: Net::HTTP::Get,
        post: Net::HTTP::Post,
        delete: Net::HTTP::Delete
      }.fetch(verb)

      request = request_class.new(uri)
      request["Accept"] = "application/json"
      request["Authorization"] = "Bearer #{@token}" if authenticate
      if body
        request["Content-Type"] = "application/json"
        request.body = JSON.generate(body)
      end

      Net::HTTP.start(
        uri.host,
        uri.port,
        use_ssl: uri.scheme == "https",
        open_timeout: @open_timeout,
        read_timeout: @read_timeout
      ) { |http| http.request(request) }
    end

    def wait_before_retry(attempt, retry_after: nil)
      wait_seconds = retry_after && retry_after > 0 ? retry_after : (2**(attempt - 1))
      @sleeper.call([ wait_seconds, MAX_RETRY_WAIT_SECONDS ].min)
    end

    def parse_json(raw_body)
      return {} if raw_body.nil? || raw_body.empty?

      JSON.parse(raw_body)
    rescue JSON::ParserError
      {}
    end

    def parse_retry_after(header_value)
      return nil if header_value.blank?

      Integer(header_value.to_s.strip, 10)
    rescue ArgumentError
      nil
    end

    def parse_time(value)
      return nil if value.blank?

      parsed = Time.iso8601(value.to_s)
      Time.zone ? parsed.in_time_zone : parsed
    rescue ArgumentError
      nil
    end

    def build_api_error(status:, payload:, retry_after:)
      hash = payload.is_a?(Hash) ? payload : {}
      error_code = hash["error_code"].presence || default_error_code(status)
      message = hash["message"].presence || "Message API returned HTTP #{status}"
      retryable = status == 202 || hash["retryable"] == true
      job_id = hash["job_id"].presence
      errors = hash["errors"].is_a?(Array) ? hash["errors"] : []
      quota_reset_at = parse_time(hash["quota_reset_at"])

      error_class = classify_error(status, error_code)
      error_class.new(
        message,
        status: status,
        error_code: error_code,
        retryable: retryable,
        job_id: job_id,
        errors: errors,
        quota_reset_at: quota_reset_at,
        retry_after: retry_after
      )
    end

    def classify_error(status, error_code)
      return QuotaExceededError if error_code == "daily_quota_exceeded"
      return RateLimitError if status == 429

      case status
      when 400 then InvalidRequestError
      when 401 then AuthenticationError
      when 403 then ForbiddenError
      when 404 then NotFoundError
      when 409 then ConflictError
      when 413 then PayloadTooLargeError
      when 422 then UnprocessableEntityError
      when 504 then TimeoutError
      when 202 then TimeoutError
      else ServerError
      end
    end

    def default_error_code(status)
      case status
      when 202 then "processing"
      when 400 then "invalid_request"
      when 401 then "unauthorized"
      when 403 then "forbidden"
      when 404 then "not_found"
      when 409 then "conflict"
      when 413 then "request_too_large"
      when 422 then "unprocessable_entity"
      when 429 then "rate_limit_exceeded"
      when 504 then "timeout"
      else "server_error"
      end
    end

    def compact_hash(value)
      return nil unless value.is_a?(Hash)

      compacted = value.reject { |_, v| v.nil? || (v.respond_to?(:empty?) && v.empty?) }
      compacted.empty? ? nil : compacted
    end
  end
end
