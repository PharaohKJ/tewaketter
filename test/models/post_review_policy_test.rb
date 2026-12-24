require "test_helper"

class PostReviewPolicyTest < ActiveSupport::TestCase
  test "default no_ng policy allows publishing with zero reviews or ok reviews and blocks on ng" do
    policy = PostReviewPolicy.new(:no_ng)

    assert policy.no_ng?
    assert_not policy.require_ok?

    assert_equal :ready, policy.gate_state(ng_count: 0, ok_count: 0)
    assert policy.publishable?(ng_count: 0, ok_count: 0)

    assert_equal :ready, policy.gate_state(ng_count: 0, ok_count: 2)
    assert policy.publishable?(ng_count: 0, ok_count: 2)

    assert_equal :blocked_ng, policy.gate_state(ng_count: 1, ok_count: 0)
    assert_not policy.publishable?(ng_count: 1, ok_count: 0)

    assert_equal :blocked_ng, policy.gate_state(ng_count: 1, ok_count: 3)
    assert_not policy.publishable?(ng_count: 1, ok_count: 3)
  end

  test "future require_ok policy awaits ok when unreviewed, allows with ok and no ng, and blocks on ng" do
    policy = PostReviewPolicy.new(:require_ok)

    assert policy.require_ok?
    assert_not policy.no_ng?

    assert_equal :awaiting_ok, policy.gate_state(ng_count: 0, ok_count: 0)
    assert_not policy.publishable?(ng_count: 0, ok_count: 0)

    assert_equal :ready, policy.gate_state(ng_count: 0, ok_count: 1)
    assert policy.publishable?(ng_count: 0, ok_count: 1)

    assert_equal :blocked_ng, policy.gate_state(ng_count: 1, ok_count: 0)
    assert_not policy.publishable?(ng_count: 1, ok_count: 0)

    assert_equal :blocked_ng, policy.gate_state(ng_count: 1, ok_count: 2)
    assert_not policy.publishable?(ng_count: 1, ok_count: 2)
  end

  test "rejects unknown policy modes" do
    assert_raises(ArgumentError) { PostReviewPolicy.new(:invalid_policy) }
  end
end
