class ProofreadJob < ApplicationJob
  queue_as :ai

  def perform(proofreading)
    proofreading.with_lock do
      return unless proofreading.pending?

      suggested_body = proofreading.source_body.gsub(/[ \t]+/, " ").strip
      suggested_body = suggested_body[0, Post::MAX_BODY_LENGTH] if proofreading.mode_shorten?
      proofreading.update!(
        status: :succeeded,
        suggested_body:,
        explanation: "モックAI校正: 余分な空白を整えました（実際のAI APIは呼び出していません）。",
        ai_model: "mock"
      )
    end
  end
end
