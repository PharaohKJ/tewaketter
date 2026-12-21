module XApi
  module ImageArguments
    private

    def validate_image!(media)
      raise InvalidRequestError, "Image data must be a non-empty byte string" unless media.is_a?(String) && !media.empty?
    end

    def validate_media_ids!(media_ids)
      return if media_ids.nil?
      return if media_ids.is_a?(Array) && media_ids.size <= 4 && media_ids.all? { |id| id.is_a?(String) && id.present? }

      raise InvalidRequestError, "media_ids must be an array of up to four non-empty strings"
    end
  end
end
