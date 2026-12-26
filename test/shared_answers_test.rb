# frozen_string_literal: true

# The shared cases' `retryAfter` and `unreadable` sections, each served by a real origin: what a 429's
# Retry-After comes to, and which 200 bodies are no answer. A lookup's answer holds no null but a place's
# two coordinates, at any depth.

require_relative 'test_helper'

class SharedAnswersTest < Minitest::Test
  include TestHelper

  RETRY_AFTER = TestHelper::CORPUS.fetch('retryAfter')
  UNREADABLE = TestHelper::CORPUS.fetch('unreadable')

  def setup
    @server = TestServer.new(delay: 0) { |_path, _body| @answer }
    @client = InternetData::Client.new(base_url: @server.base_url, cache: false, retries: 1)
  end

  def teardown
    @server.stop
  end

  def test_a_429_is_waited_out_backed_off_or_a_spent_quota_by_its_retry_after
    expected = { 'wait' => [:rate_limited, 2], 'backoff' => [:rate_limited, 2], 'quota' => [:quota_exceeded, 1] }
    RETRY_AFTER.fetch('cases').each do |c|
      value = c.fetch('value')
      @answer = [RETRY_AFTER.fetch('status'), JSON.generate(RETRY_AFTER.fetch('body')), { 'Retry-After' => value }]
      before = @server.paths.length
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      error = assert_raises(InternetData::Error, value) { @client.lookup('8.8.8.8') }

      took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      assert_equal expected.fetch(c.fetch('expect')), [error.kind, @server.paths.length - before], value
      assert_operator took, :<, 5, "#{value}: the header's time was slept"
    end
  end

  def test_a_200_that_is_no_answer_is_a_retried_server_error
    UNREADABLE.fetch('controls').each do |c|
      @answer = [UNREADABLE.fetch('status'), c.fetch('text')]

      assert_instance_of InternetData::Result, @client.lookup('8.8.8.8'), "unreadable/#{c.fetch('name')}"
    end

    wrong = UNREADABLE.fetch('cases').filter_map do |c|
      @answer = [UNREADABLE.fetch('status'), c.fetch('text')]
      outcome = outcome_of { @client.lookup('8.8.8.8') }
      "unreadable/#{c.fetch('name')}: #{outcome}, want server_error" unless outcome == 'server_error'
    end

    assert_empty wrong, wrong.join("\n")
  end

  # The same bodies as an address's entry in a batch: that address's error, and no answer.
  def test_a_batch_entry_that_is_no_answer_is_that_addresses_server_error
    served = lambda do |text|
      @answer = [200, %({"results":{"8.8.8.8":#{text}},"errors":{}})]
      @client.lookup_batch(['8.8.8.8']).fetch('8.8.8.8')
    end
    UNREADABLE.fetch('controls').each do |c|
      assert_instance_of InternetData::Result, served.call(c.fetch('text')), c.fetch('name')
    end

    wrong = UNREADABLE.fetch('cases').filter_map do |c|
      next unless json?(c.fetch('text'))

      got = served.call(c.fetch('text'))
      "unreadable/#{c.fetch('name')}: #{got.inspect}" unless got.is_a?(InternetData::Error) && got.kind == :server_error
    end

    assert_empty wrong, wrong.join("\n")
  end

  def test_a_null_in_an_as_or_a_domain_answer_is_a_retried_server_error
    asn = corpus_body('lookupAsn')
    domain = corpus_body('lookupDomain')
    wrong = []
    { 'type' => nil, 'rank' => nil, 'tier1' => nil, 'whois' => nil, 'prefixes' => nil, 'peers' => nil,
      'reverse_asn' => nil, 'hosted_domains' => { 'total' => 1, 'domains' => nil }, 'cap_reached' => nil }.each do |k, v|
      @answer = [200, JSON.generate(asn.merge(k => v))]
      outcome = outcome_of { @client.lookup_asn(9009) }
      wrong << "AS #{k}: #{outcome}" unless outcome == 'server_error'
    end
    { 'dns' => nil, 'is_disposable' => nil, 'company' => nil, 'web' => nil, 'backlinks' => nil,
      'disposable' => { 'confidence' => nil }, 'ip_ranges' => { 'domain' => 'example.com', 'redirects_to' => '',
      'total' => 0, 'ipv4' => 0, 'ranges' => [], 'domains' => nil } }.each do |k, v|
      @answer = [200, JSON.generate(domain.merge(k => v))]
      outcome = outcome_of { @client.lookup_domain('example.com') }
      wrong << "domain #{k}: #{outcome}" unless outcome == 'server_error'
    end

    assert_empty wrong, wrong.join("\n")
  end

  # A member the pinned spec does not know is none of this library's to judge.
  def test_a_null_in_a_member_the_spec_does_not_name_is_left_alone
    @answer = [200, JSON.generate(answer('8.8.8.8', 'a_later_member' => nil, 'location' =>
      answer('8.8.8.8')['location'].merge('a_later_one' => nil)))]

    result = @client.lookup('8.8.8.8')

    assert_nil result.raw['a_later_member']
    assert result.raw.key?('a_later_member')
  end

  private

  def corpus_body(call)
    CORPUS['lookup'].find { |c| c['call'] == call && c['status'] == 200 && c['body']['cap_reached'] != true }.fetch('body')
  end

  def json?(text)
    JSON.parse(text)
    true
  rescue JSON::ParserError
    false
  end

  # 'server_error' only for one that is retried and carries the status, as the cases ask.
  def outcome_of
    before = @server.paths.length
    yield
    'answered'
  rescue InternetData::Error => e
    sent = @server.paths.length - before
    return e.kind.to_s unless e.kind == :server_error

    e.retryable? && e.status == UNREADABLE.fetch('status') && sent == 2 ? 'server_error' : "#{sent} requests"
  rescue StandardError => e
    e.class.name
  end
end
