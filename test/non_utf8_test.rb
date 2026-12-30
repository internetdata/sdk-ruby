# frozen_string_literal: true

# An address or a User-Agent holding a byte that is no UTF-8, or text in another
# encoding: it fails on its own, never a whole batch and never with a raw error.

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

  # As a column or a file read in a wide encoding hands it over.
  WIDE = %w[UTF-16LE UTF-16BE UTF-16 UTF-32LE ISO-2022-JP].freeze

  def test_an_address_in_another_encoding_is_no_address
    WIDE.each do |encoding|
      Typhoeus::Expectation.clear
      bodies = batch_origin
      client = InternetData::Client.new(cache: false, retries: 0)
      ip = PUBLIC_IP.encode(encoding)
      answers = client.lookup_batch([ip, '1.1.1.1'])

      assert_equal :bad_request, answers[ip].kind, encoding
      assert_instance_of InternetData::Result, answers['1.1.1.1']
      assert_equal ['1.1.1.1'], bodies.first['ips'], encoding
      refute client.bogon?(ip), encoding
      refute InternetData.bogon?('10.0.0.1'.encode(encoding)), encoding
      assert_equal :bad_request, assert_raises(InternetData::Error) { client.lookup(ip) }.kind, encoding
    end
  end

  def test_a_user_agent_asn_or_domain_in_another_encoding_is_sent_as_its_utf8_text
    sent = []
    Typhoeus.stub(%r{\A#{Regexp.escape(BASE_URL)}/}).and_return do |request|
      sent << [request.url.delete_prefix(BASE_URL), request.options[:params]&.values&.first]
      json_response(400, { 'error' => 'no' })
    end
    client = InternetData::Client.new(cache: false, retries: 0)
    WIDE.first(4).each do |encoding|
      sent.clear
      agent = "Googlebot \u00E9".encode(encoding)
      [
        -> { client.lookup(PUBLIC_IP, user_agent: agent) },
        -> { client.my_ip(user_agent: agent) },
        -> { client.lookup_asn('AS9009'.encode(encoding)) },
        -> { client.lookup_domain('example.com'.encode(encoding)) },
      ].each { |call| assert_equal :bad_request, assert_raises(InternetData::Error) { call.call }.kind, encoding }

      assert_equal ["Googlebot \u00E9", "Googlebot \u00E9"], sent.first(2).map(&:last), encoding
      assert_equal ['/asn/AS9009', '/domain/example.com'], sent.last(2).map(&:first), encoding
    end
  end

  # Rack hands a header over as bytes, and a server that tags it UTF-8 raised out of the request.
  def test_the_header_selectors_read_a_header_holding_a_bad_byte_or_another_encoding
    selectors = InternetData::Middleware::Selectors.new do |request|
      InternetData::Middleware::RequestView.new(header: ->(name) { request[name] }, framework_ip: -> { '9.9.9.9' })
    end
    request = { 'X-Forwarded-For' => +"#{PUBLIC_IP}, #{BROKEN}", 'X-Real-IP' => +BROKEN }

    assert_equal PUBLIC_IP, selectors.xff.call(request)
    assert_equal "8.8.8.\uFFFD", selectors.xff(1).call(request)
    assert_equal "8.8.8.\uFFFD", selectors.header('X-Real-IP').call(request)

    wide = { 'X-Forwarded-For' => "#{PUBLIC_IP}, 1.1.1.1".encode('UTF-16LE'), 'X-Real-IP' => PUBLIC_IP.encode('UTF-16LE') }
    assert_equal PUBLIC_IP, selectors.xff.call(wide)
    assert_equal PUBLIC_IP, selectors.header('X-Real-IP').call(wide)
  end

  # A zone is no part of the address, whatever it holds.
  def test_a_bogon_with_a_bad_byte_in_its_zone_is_still_a_bogon
    ["::1%\xff", "fe80::1%\xff"].each do |ip|
      assert InternetData.bogon?(ip), ip.inspect
      assert InternetData::Client.new(cache: false, retries: 0).lookup(ip).bogon?, ip.inspect
    end
  end

  def test_a_user_agent_in_a_byte_encoding_is_sent_as_utf8_as_a_batch_sends_it
    sent = []
    Typhoeus.stub(%r{\A#{Regexp.escape(BASE_URL)}/}).and_return do |request|
      sent << request.options[:params][:user_agent]
      json_response(200, answer(PUBLIC_IP))
    end
    client = InternetData::Client.new(cache: false, retries: 0)
    ["Googlebot \u00E9".encode('ISO-8859-1'), "Googlebot \u00E9".b, +"Googlebot \xff"].each do |agent|
      client.lookup(PUBLIC_IP, user_agent: agent)
    end

    assert_equal ["Googlebot \u00E9", "Googlebot \u00E9", "Googlebot \uFFFD"], sent
  end

  def test_the_middleware_reads_an_address_its_selector_answers_in_a_wide_encoding
    calls = stub_lookups(PUBLIC_IP => { body: answer(PUBLIC_IP) })
    core = InternetData::Middleware::Core.new(->(request) { request }, api_key: API_KEY, on_warn: ->(_m) {})
    %w[UTF-16 UTF-16LE UTF-32].each do |encoding|
      assert_equal PUBLIC_IP, core.evaluate(PUBLIC_IP.encode(encoding)).ip, encoding
    end

    assert_equal ["#{BASE_URL}/#{PUBLIC_IP}"], calls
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
