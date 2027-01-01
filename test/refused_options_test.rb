# frozen_string_literal: true

# An option no call can run on is refused where it is set, a nil is always
# "unset", and a value nothing can match is refused when the middleware is built.

require 'pp'

require_relative 'test_helper'
require 'internetdata/middleware'

class RefusedOptionsTest < Minitest::Test
  include TestHelper

  PUBLIC_IP = '45.83.91.1'
  Req = Struct.new(:ip)
  SELECTORS = InternetData::Middleware::Selectors.new do |request|
    InternetData::Middleware::RequestView.new(header: ->(_name) {}, framework_ip: -> { request.ip })
  end

  def setup
    Typhoeus::Expectation.clear
  end

  def teardown
    Typhoeus::Expectation.clear
  end

  def core(**options)
    InternetData::Middleware::Core.new(SELECTORS.default, on_warn: ->(_m) {}, on_error: ->(_m) {}, **options)
  end

  def request
    Req.new(PUBLIC_IP)
  end

  def transport_of(client)
    client.instance_variable_get(:@transport)
  end

  # `timeout: nil` built a client with no bound at all. Run over a socket, since a
  # stub never reaches curl; the default is swapped for a short one.
  def test_a_nil_timeout_is_the_default_and_never_no_bound
    server = TestServer.new(delay: 4)
    with_default_timeout(0.4) do
      client = InternetData::Client.new(base_url: server.base_url, timeout: nil, retries: 0, cache: false)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      error = assert_raises(InternetData::Error) { client.lookup(PUBLIC_IP) }
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      assert_equal :network, error.kind
      assert_operator elapsed, :<, 2
    end
  ensure
    server&.stop
  end

  def test_a_nil_timeout_bounds_the_transfers_connect_phase_and_zero_stays_no_bound
    transport = ->(timeout) { transport_of(InternetData::Client.new(timeout: timeout)) }

    assert_equal 30, transport.call(nil).lookup_request(PUBLIC_IP).options[:timeout]
    assert_equal 30, transport.call(nil).storage_request('https://example.test/blob').options[:connecttimeout]
    assert_equal 0, transport.call(0).lookup_request(PUBLIC_IP).options[:timeout]
  end

  def test_a_middleware_nil_retries_and_timeout_are_its_own_none_and_two_and_a_half_seconds
    server = TestServer.new(delay: 0) { |_path, _body| [500, '{"error":"down"}'] }
    core(base_url: server.base_url, api_key: API_KEY, retries: nil).evaluate(request)

    assert_equal 1, server.paths.length, 'a 500 is sent once'

    built = core(api_key: API_KEY, timeout: nil).instance_variable_get(:@client)
    assert_equal 2.5, transport_of(built).lookup_request(PUBLIC_IP).options[:timeout]
    zero = core(api_key: API_KEY, timeout: 0).instance_variable_get(:@client)
    assert_equal 0, transport_of(zero).lookup_request(PUBLIC_IP).options[:timeout]
  ensure
    server&.stop
  end

  def test_an_option_that_cannot_be_called_is_refused_where_the_middleware_is_built
    [5, true, 'x', Object.new].each do |value|
      %i[skip ip_selector on_warn on_error].each do |option|
        assert_raises(ArgumentError, "#{option} #{value.inspect}") do
          InternetData::Middleware::Core.new(SELECTORS.default, api_key: API_KEY, option => value)
        end
      end
    end
    assert_nil core(skip: ->(_) { true }).evaluate(request)
    calls = stub_lookups(PUBLIC_IP => { body: answer(PUBLIC_IP) })
    client = InternetData::Client.new(cache: false, retries: 0)
    assert_equal PUBLIC_IP, core(client: client, skip: nil, ip_selector: nil).evaluate(request).ip
    assert_equal PUBLIC_IP, core(client: client, skip: false, ip_selector: false).evaluate(request).ip,
                 'false is unset too'
    assert_equal 2, calls.length
  end

  def test_a_per_call_concurrency_of_false_is_refused_and_only_nil_is_unset
    calls = stub_lookups(PUBLIC_IP => { body: answer(PUBLIC_IP) })
    client = InternetData::Client.new(cache: false)

    [false, 0, -1, 1.5, '2', Float::NAN].each do |value|
      error = assert_raises(InternetData::Error, "concurrency #{value.inspect}") do
        client.lookup_batch([PUBLIC_IP], concurrency: value)
      end
      assert_equal :bad_request, error.kind
    end
    assert_empty calls
    assert_equal [PUBLIC_IP], client.lookup_batch([PUBLIC_IP], concurrency: nil).keys
  end

  def test_a_cache_option_that_cannot_hold_an_answer_is_refused_where_the_client_is_built
    ttls = [0, 0.0, Float::NAN, -1, 1e-9, 0.0005, Float::INFINITY, nil, '60', true, Complex(60, 0)]
    ttls.each do |value|
      error = assert_raises(ArgumentError, "cache_ttl #{value.inspect}") { InternetData::Client.new(cache_ttl: value) }
      assert_match(/cache_ttl/, error.message)
    end
    [0, -1, 1.5, Float::NAN, Float::INFINITY, '5', '', true, nil, 5r].each do |value|
      error = assert_raises(ArgumentError, "cache_max_size #{value.inspect}") do
        InternetData::Client.new(cache_max_size: value)
      end
      assert_match(/cache_max_size/, error.message)
    end
    assert_instance_of InternetData::Client, InternetData::Client.new(cache: false, cache_ttl: 0, cache_max_size: 0)
    assert_instance_of InternetData::Client, InternetData::Client.new(cache_ttl: 0.001, cache_max_size: 1)
  end

  def test_a_base_url_no_request_can_go_to_is_refused_where_the_client_is_built
    ['api.internetdata.io', '', 'localhost:8080', 'ftp://example.test', 'https://', 'http://[bad'].each do |value|
      error = assert_raises(ArgumentError, value.inspect) { InternetData::Client.new(base_url: value) }
      assert_match(/base_url/, error.message)
    end
    assert_equal 'https://api.internetdata.io/x',
                 transport_of(InternetData::Client.new(base_url: nil)).build_request_url('/x')
    assert_instance_of InternetData::Client, InternetData::Client.new(base_url: 'http://[::1]:9/base')
  end

  # A refused base URL is repeated in the error, which gets logged, so one holding a login is not.
  def test_a_refused_base_url_holding_a_login_is_not_repeated
    values = ['ftp://alice:s3cretpw@h', 'alice:s3cretpw@h', 'https//alice:s3cretpw@h', 'https://alice:s3 cretpw@h',
              'https://alice:s3cretpw@', URI.parse('ftp://alice:s3cretpw@h'), 'https://alice:s3cretpw%40h']
    values.each do |value|
      error = assert_raises(ArgumentError) { InternetData::Client.new(base_url: value) }

      assert_match(/base_url/, error.message)
      refute_includes error.full_message(highlight: false), 's3cret', value.to_s
    end
  end

  # One that is accepted keeps its login to itself: no request, dump or link for a browser carries it.
  def test_a_login_in_a_base_url_is_never_sent_or_printed
    server = TestServer.new(delay: 0) { [200, JSON.generate(TestHelper.answer('8.8.8.8'))] }
    url = server.base_url.sub('//', '//alice:s3cretpw@')
    client = InternetData::Client.new(base_url: url, api_key: API_KEY, retries: 0)
    client.lookup('8.8.8.8')
    server.stop

    printed = [client.inspect, client.database.inspect, client.oauth.inspect,
               client.oauth.authorization_url('id', 'http://127.0.0.1/cb', 'challenge')]
    printed.each { |text| refute_includes text, 's3cret' }
  end

  # Ruby's own encoding errors, which name no option, came out of the constructor for these.
  def test_a_key_or_base_url_in_an_encoding_no_request_holds_is_refused_by_name
    wide = %w[UTF-16LE UTF-16BE UTF-16 UTF-32LE].to_h { |name| [name, ->(text) { text.encode(name) }] }
    wide['bad UTF-8'] = ->(text) { "#{text}\xff" }
    wide.each do |name, as|
      { api_key: 'k_s3cretpw', base_url: 'https://alice:s3cretpw@h.test' }.each do |option, value|
        error = assert_raises(ArgumentError, "#{option} #{name}") { InternetData::Client.new(option => as.call(value)) }

        assert_match(/\A#{option} must be/, error.message, name)
        refute_includes error.full_message(highlight: false).b, 's3cret', name
        assert_raises(ArgumentError, "#{option} #{name}") { core(option => as.call(value)) }
      end
    end
    assert_instance_of InternetData::Client, InternetData::Client.new(api_key: API_KEY.b)
  end

  # A Symbol and a Range are written naturally and were accepted, and never matched.
  def test_a_symbol_compares_as_its_name_and_a_range_covers_a_number
    result = InternetData::Result.new(answer(PUBLIC_IP, 'asn' => answer(PUBLIC_IP)['asn'].merge('asn' => 212_238),
                                                        'pubproxy' => { 'protocols' => %w[socks5], 'num_ports' => 3 }))
    match = ->(condition) { InternetData::Middleware::Condition.matches?(condition, result) }

    assert match.call({ location: { country: :AT } })
    assert match.call({ location: { country: :at } })
    refute match.call({ location: { country: :de } })
    assert match.call({ location: { country: [:DE, :AT] } })
    assert match.call({ pubproxy: { protocols: :socks5 } })
    assert match.call({ asn: { asn: 200_000..220_000 } })
    assert match.call({ asn: { asn: [1..2, 200_000..] } })
    assert match.call({ asn: { asn: ..300_000 } })
    assert match.call({ pubproxy: { num_ports: 3..3 } })
    refute match.call({ pubproxy: { num_ports: 1...3 } })
    refute match.call({ asn: { asn: 1..5 } })
    refute match.call({ location: { country: 1..5 } }), 'a Range covers numbers alone'
    refute match.call({ asn: { type: [nil, 'satellite'] } })
    free = InternetData::Result.new(answer(PUBLIC_IP))
    refute InternetData::Middleware::Condition.matches?({ is_vpn: [nil, true] }, free),
           'a nil in a list matches no absent member'
  end

  BAD_VALUES = {
    'a Regexp' => { location: { country: /A/ } },
    'an object' => { asn: { asn: Object.new } },
    'a Set' => { location: { country: Set['AT'] } },
    'a Proc' => { is_vpn: -> { true } },
    'a Regexp in a list' => { location: { country: ['DE', /A/] } },
    'a Regexp in one condition of a list' => [{ is_tor: true }, { location: { country: /A/ } }],
    'a Range of strings' => { location: { country: 'A'..'C' } },
    'an empty Range' => { asn: { asn: 5..1 } },
    'an exclusive empty Range' => { asn: { asn: 5...5 } },
    'an endless Range both ways' => { asn: { asn: nil..nil } },
  }.freeze

  def test_a_value_no_answer_can_match_is_refused_naming_its_member
    BAD_VALUES.each do |name, condition|
      error = assert_raises(ArgumentError, name) { core(block_condition: condition) }
      assert_match(/block condition (location\.country|asn\.asn|is_vpn) /, error.message, name)
    end
    [{ location: { country: [:AT, 'DE'] } }, { asn: { asn: 1.. } }, { asn: { asn: ..5 } }].each do |condition|
      assert_predicate core(block_condition: condition), :blocking?
    end
  end

  def test_a_download_redirect_with_no_location_is_a_retried_server_error
    ['', '   ', nil].each do |location|
      sent = []
      Typhoeus.stub("#{BASE_URL}/api/v2/database/download").and_return do |req|
        sent << req
        Typhoeus::Response.new(code: 302, headers: location.nil? ? {} : { 'Location' => location })
      end
      client = InternetData::Client.new(api_key: API_KEY, retries: 1)
      error = assert_raises(InternetData::Error, location.inspect) { client.database.download_url('asn_v1', 'csvgz') }

      assert_equal :server_error, error.kind, location.inspect
      assert_equal 302, error.status, location.inspect
      assert_equal 2, sent.length, "#{location.inspect}: retried"
      Typhoeus::Expectation.clear
    end
  end

  # railties' minitest plugin defines a bare ::Rails, with no logger, in any
  # bundle that holds railties, before or without Rails itself loading.
  def test_a_client_builds_beside_a_rails_constant_without_a_logger
    defined_here = !defined?(::Rails)
    Object.const_set(:Rails, Module.new) if defined_here

    assert_instance_of InternetData::Client, InternetData::Client.new(cache: false)
  ensure
    Object.send(:remove_const, :Rails) if defined_here
  end

  private

  def with_default_timeout(seconds)
    original = InternetData::DEFAULT_TIMEOUT
    InternetData.send(:remove_const, :DEFAULT_TIMEOUT)
    InternetData.const_set(:DEFAULT_TIMEOUT, seconds)
    yield
  ensure
    InternetData.send(:remove_const, :DEFAULT_TIMEOUT)
    InternetData.const_set(:DEFAULT_TIMEOUT, original)
  end
end

# Printing a client, its accessors or a middleware core must not print the key.
class InspectTest < Minitest::Test
  include TestHelper

  def test_printing_a_client_or_what_holds_one_never_prints_the_key
    client = InternetData::Client.new(api_key: API_KEY)
    core = InternetData::Middleware::Core.new(->(_r) {}, api_key: API_KEY)
    printed = [client, client.database, client.oauth, core].flat_map { |thing| [thing.inspect, thing.pretty_inspect] }

    printed.each { |text| refute_includes text, API_KEY }
    assert_includes client.inspect, 'base_url'
  end

  def test_inspecting_a_client_or_middleware_omits_the_visitors_it_remembers
    ip = '45.83.91.1'
    agent = 'Googlebot/2.1'
    client = InternetData::Client.new(api_key: API_KEY)
    core = InternetData::Middleware::Core.new(->(_) { ip }, ->(_) { agent }, client: client, allow_bots: true)
    verdict = { 'agent' => 'Googlebot', 'kind' => 'bot', 'verdict' => 'verified' }
    calls = stub_lookups(ip => { body: answer(ip, 'user_agent' => verdict) })

    2.times { assert_equal ip, core.evaluate(Object.new).result.ip }
    assert_equal 1, calls.size
    [client, core].each do |object|
      [object.inspect, object.pretty_inspect].each do |text|
        refute_includes text, ip
        refute_includes text, agent
      end
    end
  ensure
    Typhoeus::Expectation.clear
  end

  def test_an_oauth_answer_prints_no_token_key_or_device_code_and_still_carries_them
    secrets = { access_token: 's3cret_access', refresh_token: 's3cret_refresh', apikey: 's3cret_key' }
    tokens = InternetData::TokenResponse.new(secrets.merge(token_type: 'Bearer', expires_in: 3600, apikey_id: 'mk_1'))
    device = InternetData::DeviceAuthorization.new(device_code: 's3cret_device', user_code: 'WXYZ-1234',
                                                   verification_uri: 'https://example.test/device',
                                                   expires_in: 600, interval: 5)

    [tokens, device].each do |held|
      [held.inspect, held.to_s, held.pretty_inspect, [held].inspect, { held: held }.to_s].each do |printed|
        refute_includes printed, 's3cret'
      end
    end
    assert_includes tokens.inspect, 'expires_in=3600'
    assert_includes tokens.inspect, 'apikey_id="mk_1"'
    assert_includes device.inspect, 'user_code="WXYZ-1234"'
    secrets.each { |name, value| assert_equal value, tokens.public_send(name) }
    assert_equal 's3cret_access', tokens.to_hash[:access_token]
    assert_equal %w[s3cret_access s3cret_refresh s3cret_key],
                 JSON.parse(tokens.to_json).values_at('access_token', 'refresh_token', 'mslm:apikey')
    assert_equal 's3cret_device', JSON.parse(JSON.generate([device]))[0]['device_code']
  end
end
