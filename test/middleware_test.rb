# frozen_string_literal: true

require_relative 'test_helper'
require 'internetdata/middleware'

# The middleware half of the shared conformance corpus, plus the Ruby-specific
# parts of it.
#
# The corpus needs no translation here at all: this SDK's Result is backed by
# the raw wire hash, so `{ 'location' => { 'country' => ... } }` is both what
# the corpus holds and what a caller writes. Symbol keys work too.
class MiddlewareTest < Minitest::Test
  include TestHelper

  MIDDLEWARE = TestHelper::CORPUS['middleware']
  FREE = TestHelper::CORPUS['lookup'].find { |c| c['name'] == 'free-answer' }.fetch('body')
  PAID = TestHelper::CORPUS['lookup'].find { |c| c['name'] == 'paid-full-shape' }.fetch('body')
  PUBLIC_IP = PAID.fetch('ip')

  # The least a framework can offer, so the core is exercised without one.
  Req = Struct.new(:headers, :ip) do
    def initialize(headers = {}, ip = PUBLIC_IP)
      super(headers.transform_keys { |k| k.to_s.downcase }, ip)
    end
  end

  SELECTORS = InternetData::Middleware::Selectors.new do |request|
    InternetData::Middleware::RequestView.new(
      header: ->(name) { request.headers[name.downcase] },
      framework_ip: -> { request.ip }
    )
  end

  def setup
    Typhoeus::Expectation.clear
  end

  def teardown
    Typhoeus::Expectation.clear
  end

  def core(**options)
    InternetData::Middleware::Core.new(SELECTORS.default, **options)
  end

  # The core's log limiter, read from `clock` in place of the monotonic clock.
  def limit_on(subject, clock)
    interval = InternetData::Middleware::CAPPED_LOG_INTERVAL
    subject.instance_variable_set(:@capped_log, InternetData::Middleware::Throttle.new(interval, clock: clock))
  end

  def serving(body, status: 200, headers: {})
    ip = body['ip'] || PUBLIC_IP
    calls = stub_lookups(ip => { status: status, body: body, headers: headers })
    [InternetData::Client.new(cache: false, retries: 0), calls]
  end

  def test_corpus_conditions
    MIDDLEWARE['conditions'].each do |c|
      why = "#{c['name']}: #{c['why']}"
      result = if c['bogon']
                 InternetData::Bogon.result(c['bogon'])
               else
                 client, = serving(c['body'])
                 client.lookup(c['body']['ip'])
               end

      assert_equal c['expect']['blocked'],
                   InternetData::Middleware::Condition.matches?(c['condition'], result), why
      assert_equal c['expect']['missing'].sort,
                   InternetData::Middleware::Condition.missing_members(c['condition'], result).sort,
                   why
      Typhoeus::Expectation.clear
    end
  end

  def test_corpus_refuses_a_condition_that_constrains_nothing
    MIDDLEWARE['invalidConditions'].each do |c|
      error = assert_raises(ArgumentError, "#{c['name']}: #{c['why']}") do
        core(block_condition: c['condition'])
      end
      assert_match(/constrains nothing/, error.message)
    end
  end

  def test_enriches_without_blocking_when_no_condition_is_configured
    client, = serving(FREE)
    lookup = core(client: client).evaluate(Req.new)

    refute lookup.blocked?
    assert_equal 'AT', lookup.result.location['country']
    assert_equal 9009, lookup.result.asn['asn']
    assert_equal PUBLIC_IP, lookup.ip
  end

  def test_a_country_condition_blocks_without_a_key_and_another_country_passes
    client, = serving(FREE)
    blocking = core(client: client, block_condition: { location: { country: %w[DE AT] } })
    passing = core(client: client, block_condition: { location: { country: 'DE' } })

    assert blocking.evaluate(Req.new).blocked?
    refute passing.evaluate(Req.new).blocked?
  end

  def test_skip_claims_the_request_and_costs_no_lookup
    client, calls = serving(PAID)
    assert_nil core(client: client, skip: ->(_r) { true }).evaluate(Req.new)
    assert_empty calls
  end

  def test_fails_open_on_a_lookup_error_and_closed_only_when_asked
    client, = serving({ 'ip' => PUBLIC_IP, 'error' => 'boom' }, status: 500)
    opened = core(client: client, block_condition: { 'location' => { 'country' => 'AT' } })
    lookup = opened.evaluate(Req.new)

    refute lookup.blocked?
    assert_kind_of InternetData::Error, lookup.error
    assert_nil lookup.result

    closed = core(client: client, block_condition: { 'location' => { 'country' => 'AT' } }, fail_closed: true)
    assert closed.evaluate(Req.new).blocked?
  end

  def test_a_rate_limit_still_fails_open
    client, = serving({ 'ip' => PUBLIC_IP, 'error' => 'rate limit exceeded' },
                      status: 429, headers: { 'Retry-After' => '30' })
    lookup = core(client: client, block_condition: { location: { country: 'AT' } }).evaluate(Req.new)

    refute lookup.blocked?
    assert_equal :rate_limited, lookup.error.kind
  end

  # A capped lookup is a failed one: nothing attached, let through or refused
  # under fail_closed, and one error-level line naming quota_exceeded a minute
  # however many requests fail open. A key's lookups past the quota would
  # otherwise run on without the fields a condition was written for.
  def test_a_capped_lookup_fails_open_with_nothing_attached_and_logs_once_a_minute
    c = MIDDLEWARE.fetch('capped')
    log = c['expect']['log']
    assert_equal %w[error quota_exceeded], [log['level'], log['names']]
    assert_equal log['atMostPerSeconds'], InternetData::Middleware::CAPPED_LOG_INTERVAL
    client, calls = serving(c['body'])
    errors = []
    subject = core(client: client, block_condition: { location: { country: 'AT' } },
                   on_error: ->(m) { errors << m }, on_warn: ->(m) { flunk("warned: #{m}") })
    now = 1000.0
    interval = InternetData::Middleware::CAPPED_LOG_INTERVAL
    throttle = InternetData::Middleware::Throttle.new(interval, clock: -> { now })
    subject.instance_variable_set(:@capped_log, throttle)

    5.times do
      lookup = subject.evaluate(Req.new)

      refute lookup.blocked?, 'it fails open'
      assert_nil lookup.result, 'with nothing attached'
      assert_equal :quota_exceeded, lookup.error.kind
      assert_equal true, lookup.error.result.cap_reached, 'the basics stay on the error'
    end
    assert_equal 5, calls.length, 'the client had no cache, so every request looked up'
    assert_equal 1, errors.length, 'one line however many requests fail open'
    assert_match(/quota_exceeded/, errors.first)
    refute_match(/\d/, errors.first, 'no figure')

    now += 59.9
    subject.evaluate(Req.new)
    assert_equal 1, errors.length, 'still inside the minute'
    now += 0.1
    2.times { subject.evaluate(Req.new) }
    assert_equal 2, errors.length, 'a minute on it logs again'
  end

  def test_a_capped_lookup_is_refused_under_fail_closed_and_each_middleware_logs_for_itself
    client, = serving(MIDDLEWARE.fetch('capped')['body'])
    lines = { first: [], second: [] }
    closed = core(client: client, block_condition: { location: { country: 'AT' } }, fail_closed: true,
                  on_error: ->(m) { lines[:first] << m })
    other = core(client: client, on_error: ->(m) { lines[:second] << m })

    assert closed.evaluate(Req.new).blocked?
    refute other.evaluate(Req.new).blocked?, 'no condition, nothing to refuse'
    assert_equal [1, 1], [lines[:first].length, lines[:second].length]
    assert_match(/refused/, lines[:first].first)
  end

  # A key past its quota is refused with a 429 and no answer to carry: the capped
  # lookup's twin, failing open and logged on the same once-a-minute limiter.
  def test_a_spent_quota_fails_open_with_nothing_attached_and_logs_once_a_minute
    c = MIDDLEWARE.fetch('quotaSpent')
    log = c['expect']['log']
    assert_equal %w[error quota_exceeded], [log['level'], log['names']]
    assert_equal log['atMostPerSeconds'], InternetData::Middleware::CAPPED_LOG_INTERVAL
    client, calls = serving(c['body'], status: c['status'], headers: c['headers'])
    errors = []
    subject = core(client: client, block_condition: c['condition'],
                   on_error: ->(m) { errors << m }, on_warn: ->(m) { flunk("warned: #{m}") })
    now = 1000.0
    limit_on(subject, -> { now })

    5.times do
      lookup = subject.evaluate(Req.new)

      assert_equal c['expect']['failOpen']['passes'], !lookup.blocked?, 'it fails open'
      assert_equal c['expect']['failOpen']['attached'], !lookup.result.nil?, 'with nothing attached'
      assert_equal :quota_exceeded, lookup.error.kind
      assert_nil lookup.error.result, 'a spent quota carries no answer'
    end
    assert_equal 5, calls.length, 'the client had no cache, so every request looked up'
    assert_equal 1, errors.length, 'one line however many requests fail open'
    assert_match(/quota_exceeded/, errors.first)

    now += 59.9
    subject.evaluate(Req.new)
    assert_equal 1, errors.length, 'still inside the minute'
    now += 0.1
    2.times { subject.evaluate(Req.new) }
    assert_equal 2, errors.length, 'a minute on it logs again'
  end

  def test_a_spent_quota_is_refused_under_fail_closed_and_each_middleware_logs_for_itself
    c = MIDDLEWARE.fetch('quotaSpent')
    client, = serving(c['body'], status: c['status'], headers: c['headers'])
    lines = { first: [], second: [] }
    closed = core(client: client, block_condition: c['condition'], fail_closed: true,
                  on_error: ->(m) { lines[:first] << m })
    other = core(client: client, on_error: ->(m) { lines[:second] << m })

    assert_equal !c['expect']['failClosed']['passes'], closed.evaluate(Req.new).blocked?
    refute other.evaluate(Req.new).blocked?, 'no condition, nothing to refuse'
    assert_equal [1, 1], [lines[:first].length, lines[:second].length]
    assert_match(/refused/, lines[:first].first)
  end

  # Without an on_error the line goes to stderr, where a site's log collector reads it.
  def test_a_spent_quota_is_written_to_stderr_without_an_on_error
    c = MIDDLEWARE.fetch('quotaSpent')
    client, = serving(c['body'], status: c['status'], headers: c['headers'])
    _, err = capture_io { core(client: client, block_condition: c['condition']).evaluate(Req.new) }

    assert_match(/\A\[internetdata\] error: lookups fail with quota_exceeded: /, err)
  end

  # A capped answer and a spent quota are one limiter: within a minute of each
  # other they log once.
  def test_a_capped_answer_and_a_spent_quota_share_the_limiter
    capped = MIDDLEWARE.fetch('capped')
    spent_ip = '45.83.91.1'
    spent = MIDDLEWARE.fetch('quotaSpent')
    stub_lookups(
      capped['body']['ip'] => { status: 200, body: capped['body'] },
      spent_ip => { status: spent['status'], body: spent['body'], headers: spent['headers'] }
    )
    errors = []
    client = InternetData::Client.new(cache: false, retries: 0)
    subject = core(client: client, on_error: ->(m) { errors << m })
    now = 1000.0
    limit_on(subject, -> { now })

    capped_ip = capped['body']['ip']
    refute_nil subject.evaluate(Req.new({}, capped_ip)).error.result, 'the capped answer carries itself'
    assert_nil subject.evaluate(Req.new({}, spent_ip)).error.result
    assert_equal 1, errors.length, 'two kinds, one minute, one line'
    now += InternetData::Middleware::CAPPED_LOG_INTERVAL
    subject.evaluate(Req.new({}, spent_ip))
    assert_equal 2, errors.length, 'a minute on, the spent quota logs'
    subject.evaluate(Req.new({}, capped_ip))
    assert_equal 2, errors.length, 'and holds the capped answer back'
  end

  # Only a quota_exceeded writes the line: a 500, a rate limit and a refused key do not.
  # A failure that passes by itself is a warning, never an error.
  def test_a_failure_that_passes_logs_a_warning_and_no_error
    {
      'a 500' => [{ 'error' => 'lookup failed' }, 500, {}],
      'a rate limit' => [{ 'error' => 'rate limit exceeded' }, 429, { 'Retry-After' => '30' }],
    }.each do |name, (body, status, headers)|
      client, = serving({ 'ip' => PUBLIC_IP }.merge(body), status: status, headers: headers)
      errors = []
      warnings = []
      lookup = core(client: client, on_error: ->(m) { errors << m }, on_warn: ->(m) { warnings << m })
               .evaluate(Req.new)

      refute_equal :quota_exceeded, lookup.error.kind, name
      assert_nil lookup.result, name
      assert_empty errors, "#{name} logs no error"
      assert_equal 1, warnings.length, name
    end
  end

  def test_a_private_client_address_warns_once_and_never_reaches_the_network
    client, calls = serving(PAID)
    warnings = []
    subject = core(client: client, block_condition: { 'location' => { 'country' => 'AT' } },
                   on_warn: ->(m) { warnings << m })

    2.times do
      lookup = subject.evaluate(Req.new({}, '10.0.0.7'))
      refute lookup.blocked?
      assert lookup.result.bogon?
    end

    assert_empty calls
    assert_equal 1, warnings.length, 'a per-request warning is an outage of its own'
    assert_match(/not a public address/, warnings.first)
  end

  # A header a visitor writes can name a different private address on every request.
  def test_corpus_a_non_public_client_address_is_warned_of_once_whatever_the_address
    c = MIDDLEWARE['bogonWarning']
    client, calls = serving(TestHelper.answer(PUBLIC_IP))
    warnings = []
    subject = core(client: client, ip_selector: SELECTORS.header('CF-Connecting-IP'),
                   block_condition: { 'is_hosting' => true }, on_warn: ->(m) { warnings << m })

    c['ips'].each do |ip|
      assert subject.evaluate(Req.new({ 'CF-Connecting-IP' => ip })).result.bogon?, ip
    end

    assert_equal c['warnings'], warnings.length, c['why']
    assert_includes warnings.first, c['ips'].first
    assert_empty calls

    subject.evaluate(Req.new({ 'CF-Connecting-IP' => PUBLIC_IP }))

    assert_equal c['warnings'] + 1, warnings.length, 'a warning of another kind still comes out'
    assert_match(/names is_hosting/, warnings.last)
  end

  def test_twenty_thousand_private_addresses_leave_one_warning_and_one_remembered
    client, calls = serving(TestHelper.answer(PUBLIC_IP))
    warnings = []
    subject = core(client: client, ip_selector: SELECTORS.header('CF-Connecting-IP'),
                   on_warn: ->(m) { warnings << m })

    20_000.times { |n| subject.evaluate(Req.new({ 'CF-Connecting-IP' => "10.#{n / 256}.#{n % 256}.1" })) }

    assert_equal 1, warnings.length
    assert_equal 1, subject.instance_variable_get(:@warned).size
    assert_empty calls
  end

  # A zone may hold any text, and a visitor may have written it into a header: the
  # corpus's, then one of letters and digits alone, which IPAddr reads too.
  def test_corpus_the_warning_names_a_zoned_address_without_its_zone
    zoned = MIDDLEWARE['bogonWarning']['zoned']
    [zoned['ip'], 'fe80::1%forged_log_text'].each do |ip|
      warnings = []
      core(api_key: API_KEY, ip_selector: ->(_r) { ip }, on_warn: ->(m) { warnings << m }).evaluate(Req.new)

      assert_equal 1, warnings.length, ip
      assert_includes warnings.first, "resolved the client address as #{zoned['names']},"
      refute_includes warnings.first, '%'
      refute_includes warnings.first, 'forged'
      refute_match(/[[:cntrl:]]/, warnings.first)
    end
  end

  def test_a_missing_member_warns_once_or_raises_on_request
    client, = serving(FREE)
    warnings = []
    warned = core(client: client, block_condition: { 'is_hosting' => true }, on_warn: ->(m) { warnings << m })
    2.times { warned.evaluate(Req.new) }

    assert_equal 1, warnings.length
    assert_match(/is_hosting/, warnings.first)

    strict = core(client: client, block_condition: { 'is_hosting' => true }, on_missing_field: :raise)
    error = assert_raises(ArgumentError) { strict.evaluate(Req.new) }
    assert_match(/does not include/, error.message)
  end

  ISPPROXY = { 'provider' => 'proxyco', 'provider_name' => 'ProxyCo', 'first_seen' => '2026-09-05',
               'last_seen' => '2026-11-20', 'confidence' => 'medium' }.freeze

  # is_ispproxy is a paid member like is_dcproxy: a condition on it blocks a served
  # true, passes a served false, and on a free answer, which lacks it, reports the
  # plan gap and never blocks.
  def test_a_condition_on_is_ispproxy_blocks_a_served_true_and_reports_a_plan_gap_on_a_free_answer
    isp = PAID.merge('is_ispproxy' => true, 'ispproxy' => ISPPROXY)
    client, = serving(isp)
    blocked = core(client: client, block_condition: { 'is_ispproxy' => true }).evaluate(Req.new)

    assert blocked.blocked?
    assert_equal ISPPROXY, blocked.result.ispproxy

    client, = serving(PAID.merge('is_ispproxy' => false, 'ispproxy' => {}))
    refute core(client: client, block_condition: { is_ispproxy: true }).evaluate(Req.new).blocked?

    client, = serving(FREE)
    warnings = []
    free = core(client: client, block_condition: { 'is_ispproxy' => true }, on_warn: ->(m) { warnings << m })
           .evaluate(Req.new)

    refute free.blocked?
    assert_equal 1, warnings.length
    assert_match(/is_ispproxy/, warnings.first)
    assert_equal ['is_ispproxy'], InternetData::Middleware::Condition.missing_members({ 'is_ispproxy' => true }, free.result)

    strict = core(client: client, block_condition: { 'is_ispproxy' => true }, on_missing_field: :raise)
    assert_match(/does not include/, assert_raises(ArgumentError) { strict.evaluate(Req.new) }.message)
  end

  PLACE = { 'category' => 'airport', 'name' => 'Heathrow Airport', 'brand' => 'Heathrow Airport Holdings',
            'city' => 'West Drayton', 'country' => 'GB', 'iata' => 'LHR', 'confidence' => 'medium',
            'latitude' => 51.4775, 'longitude' => -0.46139 }.freeze

  # is_place and place.category are paid members: a condition on either blocks a served place from a public
  # peer, with or without a point, passes a served false and an empty place, and on a free answer reports the
  # plan gap and never blocks.
  def test_a_condition_on_is_place_and_place_category_blocks_a_served_place_and_reports_a_plan_gap_on_a_free_answer
    [{ 'is_place' => true }, { 'place' => { 'category' => 'airport' } }].each do |condition|
      [PLACE, PLACE.merge('latitude' => nil, 'longitude' => nil)].each do |place|
        client, = serving(PAID.merge('is_place' => true, 'place' => place))
        decision = core(client: client, block_condition: condition).evaluate(Req.new({}, PUBLIC_IP))

        assert decision.blocked?, "#{condition} on #{place['latitude'].inspect}"
        assert_equal place, decision.result.place
        assert_equal ['Heathrow Airport', true], [decision.result.place['name'], decision.result.place?]
      end

      client, = serving(PAID.merge('is_place' => false, 'place' => {}))
      refute core(client: client, block_condition: condition).evaluate(Req.new).blocked?, condition.to_s

      client, = serving(FREE)
      warnings = []
      free = core(client: client, block_condition: condition, on_warn: ->(m) { warnings << m }).evaluate(Req.new)

      refute free.blocked?, condition.to_s
      assert_equal 1, warnings.length, condition.to_s
      assert_equal [condition.keys.first], InternetData::Middleware::Condition.missing_members(condition, free.result)
    end
  end

  # location is on every plan and its city is not, so a city condition on the
  # free answer can never fire: it is reported by its path, not passed over
  # because location itself was served.
  def test_a_paid_member_inside_an_object_every_plan_gets_is_warned_about_by_its_path
    client, = serving(FREE)
    warnings = []
    lookup = core(client: client, block_condition: { location: { city: 'Vienna' } },
                  on_warn: ->(m) { warnings << m }).evaluate(Req.new)

    refute lookup.blocked?
    assert_equal 1, warnings.length
    assert_match(/location\.city/, warnings.first)
  end

  # The free answer carries neither company nor abuse, so a term inside one is
  # reported by the object's name, never matches and never raises: the core reads
  # presence from the wire.
  def test_a_condition_inside_company_or_abuse_on_a_free_answer_reports_the_object
    client, = serving(FREE)
    conditions = { 'company' => { company: { name: 'M247' } }, 'abuse' => { abuse: { email: 'abuse@m247.ro' } } }

    conditions.each do |member, condition|
      warnings = []
      lookup = core(client: client, block_condition: condition, on_warn: ->(m) { warnings << m }).evaluate(Req.new)

      refute lookup.blocked?, member
      assert_equal 1, warnings.length, member
      assert_match(/names #{member}, which/, warnings.first)
      assert_equal [member], InternetData::Middleware::Condition.missing_members(condition, lookup.result), member
    end
  end

  def test_symbol_keys_work_as_well_as_strings
    client, = serving(PAID)
    lookup = core(client: client, block_condition: { asn: { type: 'HOSTING' }, location: { country: 'at' } })
             .evaluate(Req.new)

    # A Ruby caller writes symbols; the corpus and the wire use strings. Both
    # have to reach the same answer or one of the two is a trap.
    assert lookup.blocked?
  end

  def test_selectors_read_what_they_say_they_read
    request = Req.new({ 'X-Forwarded-For' => '203.0.113.9, 70.41.3.18, 150.172.238.178' },
                      '10.0.0.1')

    assert_equal '10.0.0.1', SELECTORS.default.call(request)
    assert_equal '203.0.113.9', SELECTORS.xff.call(request)
    assert_equal '150.172.238.178', SELECTORS.xff(1).call(request)
    assert_equal '70.41.3.18', SELECTORS.xff(2).call(request)
    assert_equal '10.0.0.1', SELECTORS.header('CF-Connecting-IP').call(request)

    cloudflared = Req.new({ 'CF-Connecting-IP' => '198.51.100.4' }, '10.0.0.1')
    assert_equal '198.51.100.4', SELECTORS.header('CF-Connecting-IP').call(cloudflared)
    assert_equal '10.0.0.1', SELECTORS.xff.call(Req.new({}, '10.0.0.1'))
  end

  def test_an_unresolvable_address_warns_and_does_not_block
    warnings = []
    subject = InternetData::Middleware::Core.new(
      ->(_r) { nil },
      api_key: API_KEY,
      block_condition: { 'location' => { 'country' => 'AT' } },
      on_warn: ->(m) { warnings << m }
    )
    lookup = subject.evaluate(Req.new)

    refute lookup.blocked?
    assert_kind_of InternetData::Error, lookup.error
    assert_match(/could not resolve a client address/, warnings.first)
  end

  # The client refuses what is not an address before sending it, so a header
  # that carried something else is a failed lookup like any other: let through.
  def test_a_selector_answering_something_that_is_not_an_address_fails_open
    client, calls = serving(PAID)
    lookup = core(client: client, ip_selector: ->(_r) { 'example.com' },
                  block_condition: { location: { country: 'AT' } }).evaluate(Req.new)

    refute lookup.blocked?
    assert_equal :bad_request, lookup.error.kind
    assert_empty calls
  end

  # Every other test hands the core a client, so a key or a bound the core
  # dropped on its way to the client it builds would pass them all.
  def test_a_core_built_from_a_key_sends_it_once_bounded_at_its_own_timeout
    sent = []
    Typhoeus.stub(%r{\A#{Regexp.escape(BASE_URL)}/}).and_return do |request|
      sent << request
      json_response(503, { 'error' => 'unavailable' })
    end
    lookup = core(api_key: API_KEY, block_condition: { location: { country: 'AT' } }).evaluate(Req.new)

    refute lookup.blocked?
    assert_equal :server_error, lookup.error.kind
    assert_equal 1, sent.length, 'a request path retries nothing by default'
    assert_equal "Bearer #{API_KEY}", sent.first.options[:headers]['Authorization']
    assert_equal 2.5, sent.first.options[:timeout]
  end
end

# A regression test for a collision the Rails gem creates, not a hypothetical:
# `defined?(Rails)` inside `module InternetData` resolves to
# `InternetData::Rails` before the top-level one, so the moment the
# internetdata-rails gem defines that namespace, building any client would raise
# NoMethodError on a module that has no `.logger`.
class RailsConstantCollisionTest < Minitest::Test
  def test_a_nested_rails_namespace_does_not_break_the_client
    InternetData.const_set(:Rails, Module.new) unless InternetData.const_defined?(:Rails, false)
    InternetData::Client.new(cache: false)
  ensure
    InternetData.send(:remove_const, :Rails) if InternetData.const_defined?(:Rails, false)
  end
end
