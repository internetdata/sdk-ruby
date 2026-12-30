# frozen_string_literal: true

# A visitor's address that a proxy wrote with its port, as the shared cases give it: read without the port and the
# brackets, whatever selector answered it.

require 'ipaddr'

require_relative 'test_helper'
require 'internetdata/middleware'

class MiddlewareForwardedPortTest < Minitest::Test
  include TestHelper

  FORWARDED = TestHelper::CORPUS['middleware']['forwardedPort']

  Req = Struct.new(:forwarded, :ip)

  SELECTORS = InternetData::Middleware::Selectors.new do |request|
    InternetData::Middleware::RequestView.new(
      header: ->(_name) { request.forwarded },
      framework_ip: -> { request.ip }
    )
  end

  def setup
    Typhoeus::Expectation.clear
    @warned = []
  end

  def teardown
    Typhoeus::Expectation.clear
  end

  def core(selector, **options)
    InternetData::Middleware::Core.new(
      selector, block_condition: { is_vpn: true }, client: InternetData::Client.new(cache: false, retries: 0),
                on_warn: ->(message) { @warned << message }, **options
    )
  end

  # The address through each way a selector can answer it: a header's selectors, the framework's accessor and a
  # caller's own.
  def ways(address)
    {
      'xff' => [SELECTORS.xff, {}, Req.new(address, nil)],
      'header' => [SELECTORS.header('X-Forwarded-For'), {}, Req.new(address, nil)],
      'default' => [SELECTORS.default, {}, Req.new(nil, address)],
      "a caller's own" => [SELECTORS.default, { ip_selector: ->(_request) { address } }, Req.new(nil, nil)],
    }
  end

  def test_an_address_is_read_without_its_port_and_brackets
    FORWARDED['cases'].each do |c|
      asked = c['asked']
      ways(c['address']).each do |way, (selector, options, request)|
        why = "#{c['name']} through #{way}"
        calls = stub_lookups(asked => { body: answer(asked, 'is_vpn' => true) })
        lookup = core(selector, **options).evaluate(request)

        assert_equal asked, lookup.ip, why
        assert_equal FORWARDED['expect']['blocked'], lookup.blocked?, why
        assert_equal FORWARDED['expect']['requests'], calls.length, why
        assert_equal asked, address_of(Typhoeus::Request.new(calls.first)), why
        Typhoeus::Expectation.clear
      end
    end
  end

  def test_a_private_address_with_a_port_is_answered_locally_and_named_without_it
    expected = FORWARDED['private']
    calls = stub_lookups({})
    lookup = core(SELECTORS.xff).evaluate(Req.new(expected['address'], nil))

    assert_equal expected['names'], lookup.ip
    assert_equal expected['requests'], calls.length
    assert_equal expected['warnings'], @warned.length
    assert_match "as #{expected['names']}, which is not", @warned.first
  end

  def test_what_is_no_address_with_a_port_is_left_as_it_is
    ['45.83.91.1:', '45.83.91.1:123456', '45.83.91.1:x', "45.83.91.1:\u0661", '45.83.91:80', '[45.83.91.1]:80',
     '[2001:4860:4860::8888]443', '[2001:4860:4860::8888]:', '2001:4860:4860::8888', '::ffff:45.83.91.1',
     "[#{'a:' * 200}]", '[fe80::1%a log line]', '[2001:4860:4860::8888 ]:443', 'unknown'].each do |text|
      stub_lookups({})
      assert_equal text, core(SELECTORS.default).evaluate(Req.new(nil, text)).ip
      Typhoeus::Expectation.clear
    end
  end

  def test_a_zoned_address_and_an_address_object_are_read_too
    calls = stub_lookups('45.83.91.1' => { body: answer('45.83.91.1') })
    assert_equal 'fe80::1%eth0', core(SELECTORS.default).evaluate(Req.new(nil, '[fe80::1%eth0]:443')).ip
    assert_equal '45.83.91.1', core(SELECTORS.default).evaluate(Req.new(nil, IPAddr.new('45.83.91.1'))).ip
    assert_equal 1, calls.length
  end

  # Only a proxy writes a port, so the client's own calls still refuse one.
  def test_the_clients_own_lookup_refuses_an_address_with_a_port
    calls = stub_lookups({})
    client = InternetData::Client.new(cache: false, retries: 0)

    error = assert_raises(InternetData::Error) { client.lookup('45.83.91.1:51234') }
    assert_equal :bad_request, error.kind
    refute client.bogon?('10.0.0.5:443')
    assert_empty calls
  end
end
