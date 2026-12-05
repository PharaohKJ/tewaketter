class SocialAccountConnectionToken
  PURPOSE = :x_social_account_connect
  EXPIRES_IN = 30.minutes

  class << self
    def generate(project:, user:, expires_in: EXPIRES_IN)
      verifier.generate(
        { "project_id" => project.id, "user_id" => user.id },
        purpose: PURPOSE,
        expires_in: expires_in
      )
    end

    def verify(token)
      return nil if token.blank?

      data = verifier.verified(token, purpose: PURPOSE)
      return nil unless data.is_a?(Hash)

      project_id = Integer(data["project_id"], exception: false)
      user_id = Integer(data["user_id"], exception: false)
      return nil unless project_id && user_id

      { project_id: project_id, user_id: user_id }
    end

    def valid?(token)
      verify(token).present?
    end

    private

    def verifier
      Rails.application.message_verifier(PURPOSE)
    end
  end
end
