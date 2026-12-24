# frozen_string_literal: true

# A batch whose chunk must wait, and one that takes an address as an IPAddr.

require 'ipaddr'

require_relative 'test_helper'

class BatchRetryTest < Minitest::Test
  include TestHelper

  def teardown
    Typhoeus::Expectation.clear
  end

  # A sleep inside the hydra's callback stopped the chunk still in flight, which
  # ran past its timeout and was sent again.
  def test_a_chunk_waiting_out_a_retry_after_costs_the_others_nothing
    ips = Array.new(1001) { |i| "45.83.#{i / 250}.#{(i % 250) + 1}" }
    limited = false
    server = TestServer.new(delay: 0) do |_path, body|
      sent = JSON.parse(body).fetch('ips')
      if sent.length == 1000 && !limited
        limited = true
        [429, '{"rc":"RATE_LIMITED"}', { 'Retry-After' => '2' }]
      else
        sleep(0.5) if sent.length == 1
        [200, TestServer.batch_body(body)]
      end
    end
    client = InternetData::Client.new(base_url: server.base_url, cache: false, retries: 1, timeout: 1)
    answers = client.lookup_batch(ips, concurrency: 2)

    assert_equal 1001, answers.length
    assert(answers.values.all? { |a| a.is_a?(InternetData::Result) }, answers.values.grep(InternetData::Error).first&.message)
    assert_equal 3, server.paths.length, 'the limited chunk twice, the other once'
  ensure
    server&.stop
  end

  def test_chunks_wait_for_a_slot_and_every_one_is_sent
    ips = Array.new(3500) { |i| "45.#{80 + (i / 62_500)}.#{(i / 250) % 250}.#{(i % 250) + 1}" }
    server = TestServer.new(delay: 0.05)
    answers = InternetData::Client.new(base_url: server.base_url, cache: false, retries: 0)
                                  .lookup_batch(ips, concurrency: 2)

    assert_equal 3500, answers.length
    assert(answers.values.all? { |a| a.is_a?(InternetData::Result) })
    assert_equal 4, server.paths.length
    assert_equal 2, server.peak
  ensure
    server&.stop
  end

  def test_an_ipaddr_is_looked_up_and_keyed_as_the_object_given
    sent = []
    Typhoeus.stub("#{BASE_URL}/batch").and_return do |request|
      sent << JSON.parse(request.options[:body]).fetch('ips')
      json_response(200, JSON.parse(TestServer.batch_body(request.options[:body])))
    end
    given = [IPAddr.new('45.83.91.1'), '45.83.91.1', IPAddr.new('2001:db9::9')]
    answers = InternetData::Client.new(cache: false, retries: 0).lookup_batch(given)

    assert_equal given, answers.keys
    assert(answers.values.all? { |a| a.is_a?(InternetData::Result) }, answers.values.inspect)
    assert_equal [['45.83.91.1', '2001:db9::9']], sent
  end

  def test_an_ipaddr_lookup_shares_the_cache_and_a_prefix_is_refused
    calls = stub_lookups('45.83.91.1' => { body: answer('45.83.91.1') })
    client = InternetData::Client.new(retries: 0)
    client.lookup('45.83.91.1')

    assert_instance_of InternetData::Result, client.lookup(IPAddr.new('45.83.91.1'))
    assert_equal 1, calls.length
    error = assert_raises(InternetData::Error) { client.lookup(IPAddr.new('45.83.91.0/24')) }
    assert_equal :bad_request, error.kind
    assert_equal 1, calls.length
  end
end
