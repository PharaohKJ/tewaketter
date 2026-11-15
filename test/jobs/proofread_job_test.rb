require "test_helper"

class ProofreadJobTest < ActiveJob::TestCase
  test "stores deterministic mock proofreading result without changing the post" do
    author = User.create!(x_uid: "x-author", username: "author", name: "Author")
    project = Project.create!(name: "Campaign", creator: author)
    post = project.posts.create!(author:, title: "Draft Title", body: "A   draft  ")
    proofreading = post.proofreadings.create!(requester: author, source_body: post.body)

    ProofreadJob.perform_now(proofreading)

    assert_equal "succeeded", proofreading.reload.status
    assert_equal "A draft", proofreading.suggested_body
    assert_equal "A   draft  ", post.reload.body
    assert_equal "mock", proofreading.ai_model
  end
end
