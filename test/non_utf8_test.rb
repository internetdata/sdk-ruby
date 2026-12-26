# frozen_string_literal: true

# An address or a User-Agent holding a byte that is no UTF-8: it fails on its
# own, never a whole batch and never with a raw error.

require_relative 'test_helper'
require 'internetdata/middleware'

class NonUtf8Test < Minitest::Test
  include TestHelper

  PUBLIC_IP = '45.83.91.1'
  BROKEN = "8.8.8.\xff"
  BROKEN_ZONE = "2001:db9::1%\xff"

  def setup
    Typhoeus::Expectation.clear
  end

  def teardown
    Typhoeus::Expectation.clear
  end

  def batch_origin
    bodies = []
    Typhoeus.stub("#{BASE_URL}/batch").and_return do |request|
      bodies << JSON.parse(request.options[:body])
      results = bodies.last['ips'].to_h { |ip| [ip, answer(ip)] }
      json_response(200, { 'results' => results, 'errors' => {} })
    end
    bodies
  end

  def test_a_batch_sends_an_agent_with_a_bad_byte_replaced_and_answers_every_address
    [+"Googlebot \xff", "Googlebot \xff".b].each do |agent|
      Typhoeus::Expectation.clear
      bodies = batch_origin
      answers = InternetData::Client.new(cache: false, retries: 0)
                                    .lookup_batch([PUBLIC_IP, '1.1.1.1'], user_agents: { PUBLIC_IP => agent })

      assert_equal [PUBLIC_IP, '1.1.1.1'], answers.keys
      assert(answers.values.all? { |a| a.is_a?(InternetData::Result) }, answers.inspect)
      assert_equal({ PUBLIC_IP => "Googlebot \uFFFD" }, bodies.first['user_agents'], agent.encoding.to_s)
    end
  end

  def test_a_batch_converts_an_agent_in_another_encoding
    [Encoding::UTF_16LE, Encoding::ISO_8859_1].each do |encoding|
      Typhoeus::Expectation.clear
      bodies = batch_origin
      InternetData::Client.new(cache: false, retries: 0)
                          .lookup_batch([PUBLIC_IP], user_agents: { PUBLIC_IP => "Googlebot \u00E9".encode(encoding) })

      assert_equal({ PUBLIC_IP => "Googlebot \u00E9" }, bodies.first['user_agents'], encoding.name)
    end
  end

  # A string tagged US-ASCII or UTF-7 holding UTF-8 text keeps it, and never fails the batch.
  def test_a_batch_reads_an_agent_it_cannot_convert_as_utf8
    %w[US-ASCII UTF-7].each do |encoding|
      Typhoeus::Expectation.clear
      bodies = batch_origin
      agent = "Googlebot \u00E9".b.force_encoding(encoding)
      InternetData::Client.new(cache: false, retries: 0).lookup_batch([PUBLIC_IP], user_agents: { PUBLIC_IP => agent })

      assert_equal({ PUBLIC_IP => "Googlebot \u00E9" }, bodies.first['user_agents'], encoding)
    end
  end

  def test_an_address_that_is_no_utf8_is_its_own_bad_request
    [BROKEN, BROKEN.b, BROKEN_ZONE].each do |ip|
      Typhoeus::Expectation.clear
      bodies = batch_origin
      client = InternetData::Client.new(cache: false, retries: 0)
      answers = client.lookup_batch([ip, PUBLIC_IP])

      assert_equal :bad_request, answers[ip].kind, ip.inspect
      assert_instance_of InternetData::Result, answers[PUBLIC_IP]
      assert_equal [PUBLIC_IP], bodies.first['ips'], ip.inspect
      next if ip.encoding == Encoding::BINARY

      error = assert_raises(InternetData::Error, ip.inspect) { client.lookup(ip) }
      assert_equal :bad_request, error.kind
      refute client.bogon?(ip)
    end
  end

  def test_the_middleware_fails_open_on_an_address_that_is_no_utf8
    selectors = InternetData::Middleware::Selectors.new do |request|
      InternetData::Middleware::RequestView.new(header: ->(_n) {}, framework_ip: -> { request })
    end
    calls = stub_lookups({})
    core = InternetData::Middleware::Core.new(selectors.default, api_key: API_KEY, allow_bots: true,
                                                                  block_condition: { is_vpn: true },
                                                                  on_warn: ->(_m) {})
    lookup = core.evaluate(BROKEN)

    refute_predicate lookup, :blocked?
    assert_equal :bad_request, lookup.error.kind
    assert_empty calls
  end
end
