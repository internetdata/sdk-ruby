# frozen_string_literal: true

# How an address matched a residential or mobile proxy pool: `match`, on the two details that have it.

require_relative 'test_helper'

class ProxyMatchTest < Minitest::Test
  include TestHelper

  IP = '45.83.91.1'
  PROXY = { 'provider' => 'oxylabs', 'provider_name' => 'Oxylabs', 'first_seen' => '2026-09-01',
            'last_seen' => '2026-11-16', 'hits' => 41, 'hits_days_pct' => 57, 'providers_num' => 3 }.freeze

  def teardown
    Typhoeus::Expectation.clear
  end

  def lookup(resproxy)
    Typhoeus::Expectation.clear
    stub_api("/#{IP}", 200, answer(IP, 'is_resproxy' => true, 'resproxy' => resproxy))
    client(cache: false).lookup(IP)
  end

  def test_an_answer_carries_match_and_two_that_differ_in_it_are_not_equal
    address = lookup(PROXY.merge('match' => 'address'))
    block = lookup(PROXY.merge('match' => 'block'))

    assert_equal 'block', block.resproxy['match']
    assert_equal 'block', block.to_h['resproxy']['match']
    assert_includes block.resproxy.inspect, 'block'
    refute_equal address, block
    refute lookup(PROXY).resproxy.key?('match')
  end

  def test_a_match_that_is_null_or_no_string_is_a_server_error
    [nil, 1, true, ['block']].each do |value|
      error = assert_raises(InternetData::Error, value.inspect) { lookup(PROXY.merge('match' => value)) }
      assert_equal :server_error, error.kind, value.inspect
    end
  end

  def test_the_generated_detail_carries_match_and_keeps_an_unknown_value
    given = InternetData::ProxyDetail.build_from_hash(PROXY.merge('match' => 'range'))

    assert_equal 'range', given.match
    assert_equal 'range', given.to_hash[:match]
    assert_includes given.inspect, 'range'
    refute_equal given, InternetData::ProxyDetail.build_from_hash(PROXY.merge('match' => 'block'))
    assert_nil InternetData::ProxyDetail.new(provider: 'oxylabs').match
  end

  # A reader named `match` must take nothing from what the object already answered.
  def test_match_hides_no_method_the_detail_had
    refute InternetData::ApiModelBase.method_defined?(:match)
    refute InternetData::ApiModelBase.private_method_defined?(:match)
  end
end
