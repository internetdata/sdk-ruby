# frozen_string_literal: true

# The published gem's lookups: without a key against prod's API and staging's,
# and with the CI key against staging's.
#
# Nothing here pins a field COUNT. A keyed answer is asserted to serve a
# superset of the keyless one, so a pricing change stays a pricing change
# instead of arriving as a red SDK build. What a keyless answer must satisfy:
# every member the basics hold, each present flag a real boolean, and a paid
# member ABSENT rather than false or 0.
#
# The CI key is on the free plan, which answers the basics on its organization's
# quota: every paid member absent, `cap_reached` false. Past the quota the API
# answers a 429 without `Retry-After`, raised as `quota_exceeded` with no answer,
# sent once and never retried, and every CI run shares that quota. A keyed lookup
# therefore EITHER answers with the basics OR is that spent quota: each is
# asserted by that relation, never by which one a run happens to see.
#
# Keyless lookups answer the basics too, and are budgeted at three a base (an
# address, an AS, a domain), each asked once a run with retries off and shared by
# the tests that read it.

require_relative '../lib/staging'

class LookupTest < Minitest::Test
  # A stable address with every member of the basics populated, and the one the
  # README teaches.
  PROBE = '146.70.116.130'
  # A second public address: a keyless or free-plan batch of one is answered as
  # its lookup, so a refused batch sends two.
  SECOND = '8.8.8.8'
  ASN = 9009
  DOMAIN = 'example.com'
  # The basics, what a lookup without a key answers for an address, an AS and a domain.
  BASICS = %w[ip is_bogon is_tor is_relay location asn hostname].freeze
  # Every member of the free plan's answer, which the basics' three free flags and objects complete.
  FREE_MEMBERS = (BASICS + %w[is_anycast tor relay]).freeze
  ASN_BASICS = %w[asn name country registry allocated domain].freeze
  DOMAIN_BASICS = %w[domain is_registered has_a has_aaaa has_mx has_ns has_cname].freeze

  def setup
    installed = Gem.loaded_specs['internetdata'].version
    skip "the lookups arrived in #{Staging::LOOKUPS_SINCE}, and #{installed} is installed" if
      installed < Staging::LOOKUPS_SINCE
  end

  def test_a_keyless_lookup_is_the_basics_on_prod_and_staging
    [Staging::PROD_URL, Staging::BASE_URL].each do |base_url|
      result = keyless_lookup(base_url)

      assert_equal PROBE, result.ip, base_url
      assert_equal false, result.is_bogon, "#{base_url}: a served answer is not a bogon"
      BASICS.each { |field| assert result.included?(field), "#{base_url}: the basics hold #{field}" }
      assert_absent(result, paid_members + %w[cap_reached], base_url)
      InternetData::Result::FLAGS.each do |flag|
        next unless result.included?(flag)

        assert_includes [true, false], result.public_send(flag), "#{base_url}: #{flag} must be a real boolean"
      end
      %w[city latitude].each do |member|
        refute result.location.key?(member), "#{base_url}: location.#{member} is a paid member"
      end
    end
  end

  def test_a_keyless_asn_and_domain_lookup_is_the_basics_on_prod_and_staging
    [Staging::PROD_URL, Staging::BASE_URL].each do |base_url|
      asn = keyless_as(base_url)
      domain = keyless_domain(base_url)

      assert_equal ASN, asn.asn, base_url
      ASN_BASICS.each { |field| assert asn.included?(field), "#{base_url}: the basics hold #{field}" }
      assert_absent(asn, %w[type num_ips whois prefixes], base_url)
      assert_equal DOMAIN, domain.domain, "#{base_url}: the API answers the domain lowercase"
      DOMAIN_BASICS.each { |field| assert domain.included?(field), "#{base_url}: the basics hold #{field}" }
      assert_absent(domain, %w[is_disposable dns ip_ranges disposable], base_url)
    end
  end

  # Asked with the CI key, so it spends none of the keyless budget: the answer, or the spent quota.
  def test_my_ip_answers_for_the_address_the_call_came_from
    skip Staging.skip_reason if Staging.skip_reason

    result = keyed_outcome { Staging.client(cache: false, retries: 0).my_ip }
    return if result.nil?

    assert_kind_of String, result.ip
    assert_equal false, result.is_bogon, 'a runner calls from a public address'
    assert_free_answer(result, 'my_ip')
  end

  def test_a_bogon_is_answered_without_touching_the_network
    client = keyless(Staging::BASE_URL)
    before = Staging.facts.length

    result = client.lookup('10.0.0.1')

    assert result.bogon?, 'a private address must be answered as a bogon'
    assert InternetData.bogon?('10.0.0.1'), 'the module function must agree with the client'
    assert_equal before, Staging.facts.length, 'the bogon path reached the network'
    # The widest shape whatever the plan.
    InternetData::Result::FLAGS.each do |flag|
      assert_equal false, result.public_send(flag), "#{flag} must be present and false on a bogon"
    end
  end

  def test_a_batch_without_a_key_is_refused_once_and_its_bogon_still_answered
    client = keyless(Staging::BASE_URL, cache: false)
    before = Staging.facts.length

    results = client.lookup_batch([PROBE, SECOND, '10.0.0.1'])

    assert results['10.0.0.1'].bogon?, '10.0.0.1 was not answered locally'
    refused = results[PROBE]
    assert_kind_of InternetData::Error, refused, 'a batch without a key must fail'
    assert_equal [:unauthorized, 401, false], [refused.kind, refused.status, refused.retryable?]
    assert_equal ['/batch'], Staging.facts[before..].map(&:path), 'one request, never retried'
    assert_equal [PROBE, SECOND], Staging.facts.last.ips, 'the bogon never left the client'
  end

  # Checked before any comparison: an unsent key answers the keyless shape,
  # which satisfies the containment below vacuously.
  def test_the_ci_key_reaches_the_wire_and_its_answer_contains_the_keyless_one
    skip Staging.skip_reason if Staging.skip_reason
    answer = keyed_answer
    return if answer.nil?

    (keyless_lookup(Staging::BASE_URL).raw.keys - answer.raw.keys).each { |field| flunk "the CI key's answer drops #{field}" }
    assert_free_answer(answer, 'a keyed lookup')
  end

  # A free key's lookup is the basics on its organization's quota, and past it a spent quota: never
  # a paid member.
  def test_a_keyed_lookup_answers_the_basics_or_raises_a_spent_quota
    skip Staging.skip_reason if Staging.skip_reason

    outcome = keyed_outcome { Staging.client(cache: false, retries: 0).lookup(PROBE) }
    return if outcome.nil?

    assert_free_answer(outcome, 'a keyed lookup')
    assert_equal PROBE, outcome.ip
  end

  def test_a_keyed_asn_and_domain_lookup_answer_the_basics_or_raise_a_spent_quota
    skip Staging.skip_reason if Staging.skip_reason
    client = Staging.client(cache: false, retries: 0)

    asn = keyed_outcome { client.lookup_asn(ASN) }
    domain = keyed_outcome { client.lookup_domain(DOMAIN) }

    [[asn, 'an AS', %w[type num_ips whois prefixes]], [domain, 'a domain', %w[is_disposable dns ip_ranges disposable]]]
      .each do |answer, name, paid|
      next if answer.nil?

      assert_equal false, answer.cap_reached, "#{name}: a free key's answer carries cap_reached, false"
      paid.each { |member| refute answer.included?(member), "#{name}: #{member} is a paid member" }
    end
  end

  def test_my_entitlement_reads_the_ci_keys_plan_and_usage
    skip Staging.skip_reason if Staging.skip_reason
    entitlement = Staging.entitlement

    assert_kind_of String, entitlement.plan.key
    assert_operator entitlement.usage.requests, :>=, 0
    assert_operator entitlement.usage.window_end, :>, entitlement.usage.window_start
  end

  def test_a_free_plan_keys_batch_of_two_is_refused_as_a_bad_request_once
    skip_unless_free_plan
    client = Staging.client(cache: false)
    before = Staging.facts.length

    results = client.lookup_batch([PROBE, SECOND])

    [PROBE, SECOND].each do |ip|
      refused = results[ip]
      assert_kind_of InternetData::Error, refused, "#{ip}: a free-plan key's batch of two must fail"
      assert_equal [:bad_request, 402, false], [refused.kind, refused.status, refused.retryable?]
    end
    assert_equal ['/batch'], Staging.facts[before..].map(&:path), 'one request, never retried'
    assert Staging.facts.last.carried_key, 'the key never reached the wire'
  end

  def test_a_free_plan_keys_batch_of_one_is_answered_or_its_entry_is_quota_exceeded
    skip_unless_free_plan

    answer = Staging.client(cache: false, retries: 0).lookup_batch([PROBE])[PROBE]

    if answer.is_a?(InternetData::Error)
      assert_spent_quota(answer, 'a batch entry')
    else
      assert_free_answer(answer, 'a batch entry')
    end
  end

  private

  # No retries, and one request a run for each of an address, an AS and a domain on each base: the tests
  # that read them share the answer, and every run asks the keyless quota for three a base.
  def keyless(base_url, **options)
    Staging.facts
    InternetData::Client.new(base_url: base_url, retries: 0, **options)
  end

  KEYLESS = {}

  def keyless_lookup(base_url)
    KEYLESS[[base_url, :address]] ||= keyless(base_url).lookup(PROBE)
  end

  def keyless_as(base_url)
    KEYLESS[[base_url, :as]] ||= keyless(base_url).lookup_asn(ASN)
  end

  def keyless_domain(base_url)
    KEYLESS[[base_url, :domain]] ||= keyless(base_url).lookup_domain(DOMAIN.upcase)
  end

  # The CI key's lookup, asked once a run and shared: its answer, or nil for a spent quota.
  def keyed_answer
    return KEYLESS[:keyed] if KEYLESS.key?(:keyed)

    before = Staging.facts.length
    result = keyed_outcome { Staging.client(retries: 0).lookup(PROBE) }
    sent = Staging.facts[before..]
    assert(sent.any? { |fact| fact.origin == Staging::BASE_URL && fact.carried_key },
           'the key never reached the wire')
    assert_equal 1, sent.length, 'one request, never retried'
    KEYLESS[:keyed] = result
  end

  # The answer a keyed call gives, or nil when the organization's quota is spent, which is a state of
  # the plan: a 429 without `Retry-After`, raised as `quota_exceeded` with no answer. Any other error fails.
  def keyed_outcome
    yield
  rescue InternetData::Error => e
    raise unless e.kind == :quota_exceeded && e.result.nil?

    assert_spent_quota(e, 'a keyed call')
    nil
  end

  # A spent quota: a 429 raised as `quota_exceeded`, never retried, with no answer to read.
  def assert_spent_quota(error, name)
    assert_equal [:quota_exceeded, 429, false, nil], [error.kind, error.status, error.retryable?, error.result],
                 "#{name}: a spent quota is a 429, never retried, with no answer (#{error.message})"
  end

  # What a free key is answered: the basics on its organization's quota, no paid member,
  # `cap_reached` false.
  def assert_free_answer(result, name)
    assert_equal false, result.cap_reached, "#{name}: a free key's answer carries cap_reached, false"
    paid_members.each { |member| refute result.included?(member), "#{name}: #{member} is a paid member" }
    FREE_MEMBERS.each { |member| assert result.included?(member), "#{name}: the basics hold #{member}" }
  end

  # Every member a paid plan's answer can hold that the free plan's does not: the library's widest shape,
  # a bogon's, less what the free plan answers, so a member the API adds joins it with the gem; the ISP
  # proxy's two are named for a gem that predates them.
  def paid_members
    @paid_members ||= ((InternetData::Bogon.result('10.0.0.1').raw.keys + %w[is_ispproxy ispproxy]).uniq - FREE_MEMBERS)
                      .reject { |member| %w[cap_reached].include?(member) }
  end

  def skip_unless_free_plan
    skip Staging.skip_reason if Staging.skip_reason
    tier = Staging.entitlement.plan.tier
    skip "the CI key is on the #{tier} plan, and this pins the free plan's batch" unless tier == 'free'
  end

  def assert_absent(result, fields, where)
    fields.each do |field|
      refute result.included?(field), "#{where}: #{field} must not be reported as included"
      # A reader a gem predating the member lacks has nothing to read.
      next unless result.respond_to?(field)

      assert_nil result.public_send(field), "#{where}: #{field} is not in the basics, so it must be absent"
      predicate = "#{field.delete_prefix('is_')}?"
      next unless result.respond_to?(predicate)

      assert_equal false, result.public_send(predicate), "#{where}: #{predicate} must answer false, never nil"
    end
  end
end
