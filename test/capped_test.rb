# frozen_string_literal: true

# What the corpus cannot pin about an answer with cap_reached true: that it is
# never retried and never returned, on every call that can carry one, whatever
# the client was built with, and that callers sharing a request all raise.

require_relative 'test_helper'

class CappedTest < Minitest::Test
  include TestHelper

  CAPPED_IP = '146.70.116.130'
  CAPPED = TestHelper.answer(CAPPED_IP, 'cap_reached' => true).freeze
  FULL = TestHelper.answer(CAPPED_IP, 'cap_reached' => false).freeze

  def teardown
    Typhoeus::Expectation.clear
  end

  def test_a_capped_answer_is_the_clients_quota_exceeded_carrying_the_answer
    stub_lookups(CAPPED_IP => { body: CAPPED })
    client = InternetData::Client.new(api_key: API_KEY)
    error = assert_raises(InternetData::Error) { client.lookup(CAPPED_IP) }

    assert_equal :quota_exceeded, error.kind
    assert_equal false, error.retryable?
    assert_equal 200, error.status
    assert_nil error.rc
    assert_equal InternetData::Error::CAPPED_MESSAGE, error.message
    assert_kind_of InternetData::Result, error.result
    assert_equal CAPPED, error.result.raw
    assert_equal CAPPED_IP, error.result.ip
    assert_equal 'AT', error.result.location['country'], 'the basics are still there to read'
  end

  # Retries are on, and a spent allowance is not a transient failure: one request.
  def test_a_capped_answer_is_never_retried_and_no_client_option_turns_the_raise_off
    calls = stub_lookups(CAPPED_IP => { body: CAPPED })
    client = InternetData::Client.new(api_key: API_KEY, retries: 5)

    assert_raises(InternetData::Error) { client.lookup(CAPPED_IP, retries: 5) }
    assert_equal 1, calls.length

    # No option turns the raise off: the constructor takes the options it always did.
    options = InternetData::Client.instance_method(:initialize).parameters.map(&:last)
    assert_equal %i[api_key base_url cache cache_max_size cache_ttl concurrency retries timeout transport],
                 options
  end

  def test_an_answer_with_every_field_and_a_bogon_and_a_keyless_answer_never_raise
    stub_lookups(CAPPED_IP => { body: FULL }, '8.8.8.8' => { body: TestHelper.answer('8.8.8.8') })
    client = InternetData::Client.new(api_key: API_KEY)

    assert_equal false, client.lookup(CAPPED_IP).cap_reached
    assert_nil client.lookup('8.8.8.8').cap_reached, 'an answer to no key carries no flag'
    assert client.lookup('10.0.0.1').bogon?
  end

  def test_my_ip_asn_and_domain_raise_with_their_own_answer_type
    stub_lookups(
      'myip' => { body: CAPPED },
      'asn/9009' => { body: ClientCapped.asn },
      'domain/example.com' => { body: ClientCapped.domain },
    )
    client = InternetData::Client.new(api_key: API_KEY)

    { my_ip: [InternetData::Result, []], lookup_asn: [InternetData::AsnResult, [9009]],
      lookup_domain: [InternetData::DomainResult, ['example.com']] }.each do |call, (type, args)|
      error = assert_raises(InternetData::Error, call.to_s) { client.public_send(call, *args) }
      assert_equal :quota_exceeded, error.kind, call
      assert_kind_of type, error.result, call
      assert_equal true, error.result.cap_reached, call
    end
  end

  def test_the_answer_no_longer_has_a_trial_expired_member
    stub_lookups(CAPPED_IP => { body: FULL })
    result = InternetData::Client.new.lookup(CAPPED_IP)

    [InternetData::Result, InternetData::AsnResult, InternetData::DomainResult].each do |type|
      refute_includes type.public_instance_methods, :trial_expired, type.name
      refute_includes type.public_instance_methods, :trial_expired?, type.name
    end
    refute InternetData::LookupResponse.attribute_map.key?(:trial_expired)
    refute_respond_to result, :trial_expired
  end

  # With no cache nothing is shared and nothing is held: every call is a request,
  # and each raises.
  def test_without_a_cache_every_call_asks_and_raises
    calls = stub_lookups(CAPPED_IP => { body: CAPPED })
    client = InternetData::Client.new(api_key: API_KEY, cache: false)

    3.times { assert_raises(InternetData::Error) { client.lookup(CAPPED_IP) } }
    assert_equal 3, calls.length
  end

  # A capped answer is cached for a minute and every hit raises: a hit never hands
  # the answer back, even the one that reads it.
  def test_a_cache_hit_raises_for_every_caller_of_the_address
    calls = stub_lookups(CAPPED_IP => { body: CAPPED })
    client = InternetData::Client.new(api_key: API_KEY)

    outcomes = Array.new(4) do
      client.lookup(CAPPED_IP)
      :returned
    rescue InternetData::Error => e
      e.kind
    end

    assert_equal [:quota_exceeded] * 4, outcomes
    assert_equal 1, calls.length
  end

  # Twenty threads on one capped address are one request, and all twenty raise.
  def test_concurrent_callers_of_a_capped_address_share_one_request_and_all_raise
    server = TestServer.new(delay: 0.2) do |path, _body|
      [200, JSON.generate(TestHelper.answer(path[1..], 'cap_reached' => true))]
    end
    client = InternetData::Client.new(base_url: server.base_url)

    outcomes = Array.new(20) do
      Thread.new do
        client.lookup('9.9.9.1')
        :returned
      rescue InternetData::Error => e
        e
      end
    end.map(&:value)

    assert_equal ['/9.9.9.1'], server.paths
    capped = outcomes.count { |o| o.is_a?(InternetData::Error) && o.kind == :quota_exceeded && o.result.cap_reached }
    assert_equal 20, capped
  ensure
    server&.stop
  end

  # A batch that takes a capped lookup's answer from the flight it joined holds its
  # error as that entry's value, and the batch still returns its other entries.
  def test_a_batch_joining_a_capped_lookup_in_flight_holds_the_error
    server = TestServer.new(delay: 0.2) do |path, body|
      if path == '/batch'
        [200, TestServer.batch_body(body)]
      else
        [200, JSON.generate(TestHelper.answer(path[1..], 'cap_reached' => true))]
      end
    end
    client = InternetData::Client.new(base_url: server.base_url)

    single = Thread.new do
      client.lookup('9.9.9.2')
    rescue InternetData::Error => e
      e
    end
    sleep 0.05
    batch = client.lookup_batch(['9.9.9.2', '9.9.9.3'])

    assert_equal ['/9.9.9.2', '/batch'], server.paths.sort, 'the batch left the lookup its address'
    assert_equal :quota_exceeded, single.value.kind
    assert_kind_of InternetData::Error, batch['9.9.9.2']
    assert_equal :quota_exceeded, batch['9.9.9.2'].kind
    assert_equal true, batch['9.9.9.2'].result.cap_reached
    assert_kind_of InternetData::Result, batch['9.9.9.3']
  ensure
    server&.stop
  end

  # The bodies an AS and a domain are capped with.
  module ClientCapped
    def self.asn
      { 'asn' => 9009, 'name' => 'M247 Europe SRL', 'country' => 'RO', 'registry' => 'ripe',
        'allocated' => '2005-06-06', 'domain' => 'm247global.com', 'cap_reached' => true }
    end

    def self.domain
      { 'domain' => 'example.com', 'is_registered' => true, 'has_a' => true, 'has_aaaa' => true,
        'has_mx' => true, 'has_ns' => true, 'has_cname' => false, 'cap_reached' => true }
    end
  end
end
