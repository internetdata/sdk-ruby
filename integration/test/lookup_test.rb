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
# The CI key is on the free plan, and its organization has usually spent the
# UTC day's lookups with every field. A keyed lookup therefore EITHER answers
# with `cap_reached` false and every field OR raises `quota_exceeded` whose
# `result` has `cap_reached` true and the basics: each is asserted by that
# relation, never by which one a run happens to see.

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
  ASN_BASICS = %w[asn name country registry allocated domain].freeze
  DOMAIN_BASICS = %w[domain is_registered has_a has_aaaa has_mx has_ns has_cname].freeze

  def setup
    installed = Gem.loaded_specs['internetdata'].version
    skip "the lookups arrived in #{Staging::LOOKUPS_SINCE}, and #{installed} is installed" if
      installed < Staging::LOOKUPS_SINCE
  end

  def test_a_keyless_lookup_is_the_basics_on_prod_and_staging
    [Staging::PROD_URL, Staging::BASE_URL].each do |base_url|
      result = keyless(base_url).lookup(PROBE)

      assert_equal PROBE, result.ip, base_url
      assert_equal false, result.is_bogon, "#{base_url}: a served answer is not a bogon"
      BASICS.each { |field| assert result.included?(field), "#{base_url}: the basics hold #{field}" }
      assert_absent(result, %w[is_vpn is_hosting vpn whois hosted_domains company abuse cap_reached],
                    base_url)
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
      client = keyless(base_url)
      asn = client.lookup_asn(ASN)
      domain = client.lookup_domain(DOMAIN.upcase)

      assert_equal ASN, asn.asn, base_url
      ASN_BASICS.each { |field| assert asn.included?(field), "#{base_url}: the basics hold #{field}" }
      assert_absent(asn, %w[type num_ips whois prefixes], base_url)
      assert_equal DOMAIN, domain.domain, "#{base_url}: the API answers the domain lowercase"
      DOMAIN_BASICS.each { |field| assert domain.included?(field), "#{base_url}: the basics hold #{field}" }
      assert_absent(domain, %w[is_disposable dns ip_ranges disposable], base_url)
    end
  end

  def test_my_ip_answers_for_the_address_the_call_came_from_on_prod_and_staging
    [Staging::PROD_URL, Staging::BASE_URL].each do |base_url|
      result = keyless(base_url).my_ip

      assert_kind_of String, result.ip, base_url
      assert_equal false, result.is_bogon, "#{base_url}: a runner calls from a public address"
    end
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
    keyed = keyed_answer.raw
    keyless_fields = keyless(Staging::BASE_URL).lookup(PROBE).raw.keys

    (keyless_fields - keyed.keys).each { |field| flunk "the CI key's answer drops #{field}" }
    assert_relation_of_cap_to_fields(keyed_answer, 'a keyed lookup')
  end

  # A key's lookup is never silently the basics: past the allowance it raises, with
  # the answer, and the same call without the allowance spent answers in full.
  def test_a_keyed_lookup_answers_in_full_or_raises_quota_exceeded_with_the_basics
    skip Staging.skip_reason if Staging.skip_reason

    outcome = keyed_outcome { Staging.client(cache: false).lookup(PROBE) }

    assert_relation_of_cap_to_fields(outcome, 'a keyed lookup')
    assert_equal PROBE, outcome.ip
  end

  def test_a_keyed_asn_and_domain_lookup_answer_in_full_or_raise_quota_exceeded_with_the_basics
    skip Staging.skip_reason if Staging.skip_reason
    client = Staging.client(cache: false)

    asn = keyed_outcome { client.lookup_asn(ASN) }
    domain = keyed_outcome { client.lookup_domain(DOMAIN) }

    [[asn, 'an AS', %w[num_ips whois]], [domain, 'a domain', %w[dns]]].each do |answer, name, paid|
      assert_includes [true, false], answer.cap_reached, "#{name}: a keyed answer carries cap_reached"
      paid.each do |member|
        assert_equal answer.cap_reached == false, answer.included?(member),
                     "#{name}: #{member} is there exactly when the answer is not capped"
      end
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

    answer = Staging.client(cache: false).lookup_batch([PROBE])[PROBE]

    if answer.is_a?(InternetData::Error)
      assert_equal :quota_exceeded, answer.kind, "a free-plan key's batch of one failed as #{answer.kind}"
      assert_equal false, answer.retryable?
      assert_kind_of InternetData::Result, answer.result
      assert_relation_of_cap_to_fields(answer.result, 'a batch entry')
    else
      assert_relation_of_cap_to_fields(answer, 'a batch entry')
    end
  end

  private

  def keyless(base_url, **options)
    Staging.facts
    InternetData::Client.new(base_url: base_url, **options)
  end

  def keyed_answer
    @keyed_answer ||= begin
      before = Staging.facts.length
      result = keyed_outcome { Staging.client.lookup(PROBE) }
      sent = Staging.facts[before..]
      assert(sent.any? { |fact| fact.origin == Staging::BASE_URL && fact.carried_key },
             'the key never reached the wire')
      result
    end
  end

  # The answer a keyed call gives: as returned, or the one a `quota_exceeded`
  # carries. Any other error, and a `quota_exceeded` that carries no answer, fails.
  def keyed_outcome
    yield
  rescue InternetData::Error => e
    raise unless e.kind == :quota_exceeded && !e.result.nil?

    assert_equal [false, 200], [e.retryable?, e.status], 'a capped answer is a 200 and is never retried'
    assert_equal true, e.result.cap_reached, 'a quota_exceeded that carries an answer carries a capped one'
    e.result
  end

  # A keyed answer carries `cap_reached`, and has every field exactly when it is false.
  def assert_relation_of_cap_to_fields(result, name)
    assert_includes [true, false], result.cap_reached, "#{name}: a keyed answer carries cap_reached"
    assert_equal result.cap_reached == false, result.included?(:is_vpn),
                 "#{name}: is_vpn is there exactly when the answer is not capped"
  end

  def skip_unless_free_plan
    skip Staging.skip_reason if Staging.skip_reason
    tier = Staging.entitlement.plan.tier
    skip "the CI key is on the #{tier} plan, and this pins the free plan's batch" unless tier == 'free'
  end

  def assert_absent(result, fields, where)
    fields.each do |field|
      assert_nil result.public_send(field), "#{where}: #{field} is not in the basics, so it must be absent"
      refute result.included?(field), "#{where}: #{field} must not be reported as included"
      predicate = "#{field.delete_prefix('is_')}?"
      next unless result.respond_to?(predicate)

      assert_equal false, result.public_send(predicate), "#{where}: #{predicate} must answer false, never nil"
    end
  end
end
