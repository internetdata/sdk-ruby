# frozen_string_literal: true

# The five v2 endpoints. Three of them nest their payload one level down, so an
# unwrap at the wrong depth returns nothing against a healthy API; each test pins
# the depth.

require 'tmpdir'
require 'yaml'

require_relative 'test_helper'

class DatabaseTest < Minitest::Test
  include TestHelper

  CHECKSUMS = {
    'md5' => 'd41d8cd98f00b204e9800998ecf8427e',
    'sha1' => 'da39a3ee5e6b4b0d3255bfef95601890afd80709',
    'sha256' => 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    'sha512' => 'cf83e1357eefb8bd',
  }.freeze

  def setup
    Typhoeus::Config.block_connection = true
  end

  def teardown
    Typhoeus::Config.block_connection = false
    Typhoeus::Expectation.clear
  end

  # A license is held against the FAMILY, and the IDs a download takes hang off
  # `versions`. Reading an ID off the family is how list() -> download() breaks.
  def test_list_unwraps_the_families_and_their_versions
    stub_api('/api/v2/database/list', 200, {
               'databases' => [{
                 'base' => 'bogon_ip', 'name' => 'Bogon IP',
                 'summary' => 'Address space that cannot appear on the public internet.',
                 'standing' => 'licensed', 'open' => false, 'license_type' => 'standard',
                 'starts' => '2026-01-01T00:00:00Z', 'expires' => nil, 'renews_at' => nil, 'notice_due_at' => nil,
                 'versions' => [{
                   'id' => 'bogon_ip_v1', 'version' => 1, 'summary' => 'v1',
                   'formats' => %w[csvgz mmdb],
                 }],
               }, {
                 'base' => 'asn', 'name' => 'ASN', 'summary' => 'Every ASN.',
                 'standing' => 'unlicensed', 'open' => true, 'license_type' => nil,
                 'starts' => nil, 'expires' => nil, 'renews_at' => nil, 'notice_due_at' => nil,
                 'versions' => [{ 'id' => 'asn_v1', 'version' => 1, 'summary' => 'v1', 'formats' => %w[csvgz] }],
               }],
             })
    databases = client.database.list

    # An Open family's standing stays as served, never derived from open.
    assert_equal [[false, 'licensed'], [true, 'unlicensed']], databases.map { |d| [d.open, d.standing] }
    assert_equal 2, databases.length
    assert_equal 'bogon_ip', databases.first.base
    assert_equal 'licensed', databases.first.standing
    assert_equal 'standard', databases.first.license_type
    assert_nil databases.first.expires
    assert_equal 'bogon_ip_v1', databases.first.versions.first.id
    assert_equal 1, databases.first.versions.first.version
    assert_equal %w[csvgz mmdb], databases.first.versions.first.formats
  end

  def test_metadata_returns_the_document_itself
    stub_api('/api/v2/database/metadata', 200, {
               'id' => 'bogon_ip_v1', 'updated' => '2026-09-04',
               'entries' => 42, 'update_freq' => 'daily',
               'schema' => { 'csvgz' => [{ 'name' => 'ip', 'type' => 'string' }] },
               'sample' => { 'csvgz' => [{ 'ip' => '10.0.0.0/8' }] },
               'size' => { 'csvgz' => 760, 'mmdb' => 3524 },
             })
    metadata = client.database.metadata('bogon_ip_v1')

    assert_equal 'bogon_ip_v1', metadata.id
    assert_equal 42, metadata.entries
    assert_equal 'daily', metadata.update_freq
    assert_equal 'ip', metadata.schema['csvgz'].first.name
    assert_equal({ 'csvgz' => [{ ip: '10.0.0.0/8' }] }, metadata.sample)
    # Per format, and what a transfer is budgeted against before it starts.
    assert_equal({ 'csvgz' => 760, 'mmdb' => 3524 }, metadata.size)
  end

  def test_checksums_returns_the_whole_digest_set_from_one_level_down
    stub_api('/api/v2/database/checksum', 200, {
               'id' => 'bogon_ip_v1', 'format' => 'csvgz', 'checksums' => CHECKSUMS,
             })
    checksums = client.database.checksums('bogon_ip_v1', 'csvgz')

    # Reading a top-level sha256 answers nil against a healthy API, which is
    # exactly what one sibling SDK shipped in its 1.0.x.
    assert_equal CHECKSUMS['sha256'], checksums.sha256
    assert_equal CHECKSUMS['md5'], checksums.md5
    assert_equal CHECKSUMS['sha1'], checksums.sha1
    assert_equal CHECKSUMS['sha512'], checksums.sha512
  end

  def test_downloads_unwraps_the_array_and_passes_a_limit
    calls = stub_api('/api/v2/database/downloads', 200, {
                       'downloads' => [{
                         'dataset_id' => 'bogon_ip_v1', 'format' => 'csvgz',
                         'outcome' => 'ok', 'sample' => true, 'open' => true, 'bytes' => 760,
                         'http_status' => 302,
                         'apikey_id' => 'mk_1234abcd', 'client_ip' => '203.0.113.7',
                         'user_agent' => 'internetdata-ruby/1.0.0',
                         'created' => '2026-09-04T10:00:00Z',
                       }],
                     })
    downloads = client.database.downloads(limit: 5)

    assert_equal 'ok', downloads.first.outcome
    assert_equal 760, downloads.first.bytes
    assert_equal true, downloads.first.sample
    assert_equal true, downloads.first.open
    assert_includes calls.first.url, 'limit=5'
  end

  def test_download_url_reads_the_location_off_the_302
    location = 'https://s3.example.test/bogon_ip_v1.csv.gz?sig=abc'
    stub_api('/api/v2/database/download', 302, {}, { 'Location' => location })

    assert_equal location, client.database.download_url('bogon_ip_v1', 'csvgz')
  end

  def test_a_location_that_is_no_whole_http_url_is_a_retried_server_error_that_leaves_it_out
    ['/dl/x?sig=s3cret', '//storage.example/x?sig=s3cret', 'x?sig=s3cret', 'https:x?sig=s3cret',
     'http:///x?sig=s3cret', 'https://:443/x?sig=s3cret', 'ftp://storage.example/x?sig=s3cret',
     'https://user@/x?sig=s3cret', 'https://u:p@:443/x?sig=s3cret', 'https:// /x?sig=s3cret'].each do |location|
      Typhoeus::Expectation.clear
      calls = stub_api('/api/v2/database/download', 302, {}, { 'Location' => location })
      error = assert_raises(InternetData::Error, location) do
        client(retries: 1).database.download_url('bogon_ip_v1', 'csvgz')
      end

      assert_equal [:server_error, 302], [error.kind, error.status], location
      assert_equal 2, calls.length, location
      refute_includes error.full_message(highlight: false), 's3cret', location
    end
  end

  def test_a_whole_url_in_any_case_with_a_login_or_an_ipv6_host_is_handed_back
    ['HTTPS://storage.example/x', 'https://u:p@storage.example:9000/x', 'http://[::1]:9000/x?sig=a'].each do |location|
      Typhoeus::Expectation.clear
      stub_api('/api/v2/database/download', 302, {}, { 'Location' => location })

      assert_equal location, client.database.download_url('bogon_ip_v1', 'csvgz')
    end
  end

  # As a column or a file read in a wide encoding hands an ID over: it raised
  # Encoding::CompatibilityError from the generated client's pattern test.
  def test_an_id_a_format_or_a_build_in_a_wide_encoding_is_sent_as_its_utf8_text
    %w[UTF-16LE UTF-16BE UTF-16 UTF-32LE].each do |encoding|
      Typhoeus::Expectation.clear
      location = 'https://s3.example.test/x'
      links = stub_api('/api/v2/database/download', 302, {}, { 'Location' => location })
      metadata = stub_api('/api/v2/database/metadata', 400, { 'rc' => 'INVALID_ID' })
      sums = stub_api('/api/v2/database/checksum', 400, { 'rc' => 'INVALID_ID' })
      wide = ->(text) { text.encode(encoding) }

      assert_equal location, client.database.download_url(wide.call('vpn_ip_v1'), wide.call('mmdb'),
                                                          build: wide.call('20261105.0t53s5'))
      assert_raises(InternetData::Error) { client.database.metadata(wide.call('vpn_ip_v1')) }
      assert_raises(InternetData::Error) { client.database.checksums(wide.call('vpn_ip_v1'), 'mmdb') }

      url = links.first.url
      %w[id=vpn_ip_v1 format=mmdb build=20261105.0t53s5].each { |param| assert_includes url, param, encoding }
      assert_includes metadata.first.url, 'id=vpn_ip_v1', encoding
      assert_includes sums.first.url, 'id=vpn_ip_v1', encoding
    end
  end

  def test_an_id_or_a_build_that_is_no_valid_text_is_a_bad_request_with_nothing_sent
    Typhoeus::Config.block_connection = true
    calls = []
    Typhoeus.stub(/./).and_return { |request| calls << request.url }
    broken = [+"bogon\xff", "a\x00".b.force_encoding('UTF-16LE').byteslice(0, 1), "\x00\xd8".b.force_encoding('UTF-16LE')]
    broken.each do |text|
      [
        -> { client.database.metadata(text) },
        -> { client.database.checksums(text, 'mmdb') },
        -> { client.database.download_url(text, 'mmdb') },
        -> { client.database.download_url('bogon_ip_v1', 'mmdb', build: text) },
        -> { client.database.download_bytes('bogon_ip_v1', text) },
      ].each do |call|
        error = assert_raises(InternetData::Error, text.inspect) { call.call }
        assert_equal [:bad_request, nil], [error.kind, error.status], text.inspect
      end
    end
    assert_empty calls
  ensure
    Typhoeus::Config.block_connection = false
  end

  # A link answered with a 2xx in place of the 302 is retried; through 2.5.2 its
  # error carried no status.
  def test_a_2xx_in_place_of_the_redirect_is_a_retried_server_error_with_its_status
    calls = stub_api('/api/v2/database/download', 200, { 'url' => 'https://s3.example.test/x' })
    error = assert_raises(InternetData::Error) { client(retries: 1).database.download_url('bogon_ip_v1', 'csvgz') }

    assert_equal :server_error, error.kind
    assert_equal 200, error.status
    assert_equal 2, calls.length
  end

  def test_download_url_does_not_follow_the_redirect
    # The redirect points back at this same server, so a follow shows up as a
    # second request. Pointing it at an unresolvable host would not: curl still
    # reports the 302 and its Location after failing to chase it, so the library
    # would look correct while downloading the database against a real bucket.
    origin = Origin.new(body: 'a whole database')
    Typhoeus::Config.block_connection = false

    url = client(base_url: origin.base_url).database.download_url('bogon_ip_v1', 'csvgz')

    assert_equal "#{origin.base_url}/blob", url
    assert_equal ['/api/v2/database/download'], origin.paths
  ensure
    origin&.stop
  end

  # The v1 endpoints take a `?apikey=` query credential and the v2 ones a bearer
  # header. Sending a v2 key the v1 way would put it in every access log between
  # here and the API.
  def test_the_key_travels_as_a_bearer_header_and_never_in_the_query
    calls = stub_api('/api/v2/database/list', 200, { 'databases' => [] })

    client.database.list

    assert_equal "Bearer #{API_KEY}", calls.first.options[:headers]['Authorization']
    refute_includes calls.first.url, 'apikey'
    refute_includes calls.first.url, API_KEY
  end

  def test_a_key_is_sent_without_the_blanks_around_it
    calls = stub_api('/api/v2/database/list', 200, { 'databases' => [] })

    InternetData::Client.new(api_key: " #{API_KEY}\n", retries: 0).database.list

    assert_equal "Bearer #{API_KEY}", calls.first.options[:headers]['Authorization']
  end

  # Through 2.8.5 a CR or LF failed every call with Ethon's raw InvalidValue,
  # whose message quoted the key, and a tab, NUL or DEL went out inside it. A
  # character past ASCII that is no control goes out as its UTF-8 bytes.
  def test_a_key_with_a_control_character_is_refused_where_it_is_set
    calls = stub_api('/api/v2/database/list', 200, { 'databases' => [] })
    ["#{API_KEY}\r\nX-Injected: 1", "k\ney", "k\0ey", "k\tey", "k\x7Fey", "k\u0085ey"].each do |key|
      error = assert_raises(ArgumentError, key.inspect) { InternetData::Client.new(api_key: key, retries: 0) }
      refute_includes error.message, key
    end
    assert_empty calls, 'no refused key reached the network'

    InternetData::Client.new(api_key: "kéy中", retries: 0).database.list
    assert_equal "Bearer kéy中", calls.first.options[:headers]['Authorization']
  end

  def test_a_missing_scope_is_unauthorized
    stub_api('/api/v2/database/list', 401, { 'rc' => 'UNAUTHORIZED' })

    error = assert_raises(InternetData::Error) { client.database.list }
    assert_equal :unauthorized, error.kind
    assert_equal 'UNAUTHORIZED', error.rc
  end

  def test_an_unlicensed_database_is_forbidden_and_carries_its_rc
    stub_api('/api/v2/database/metadata', 403, { 'rc' => 'NOT_LICENSED' })

    error = assert_raises(InternetData::Error) { client.database.metadata('vpn_ip_v1') }
    assert_equal :forbidden, error.kind
    assert_equal 'NOT_LICENSED', error.rc
    refute error.retryable?
  end

  # Every database endpoint is licensed, so a keyless client gets a 401 from each.
  # It still has to BUILD and to send no credential at all: the generated
  # Configuration applies its schemes whatever they hold, so without the
  # `auth_settings` gate this sends `Authorization: Bearer ` and `?apikey=` -
  # which is exactly what an unset `${{ secrets.X }}` interpolates to.
  def test_a_keyless_client_builds_and_presents_no_credential_at_all
    [nil, '', '   ', "\t", " \n"].each do |api_key|
      calls = stub_api('/api/v2/database/list', 200, { 'databases' => [] })

      InternetData::Client.new(api_key: api_key, retries: 0).database.list

      refute calls.first.options[:headers].key?('Authorization'),
             "api_key #{api_key.inspect} still sent an Authorization header"
      refute_includes calls.first.url, 'apikey'
    end
  end

  # The bound must cover the BODY: one that stops at the response head lets a body
  # stalled after its headers run for as long as the server likes.
  def test_a_body_stalled_after_its_headers_is_bounded
    assert_body_bounded(stall: 8)
  end

  # A byte every 20 ms never leaves one read waiting long, so only a bound on the
  # whole attempt ends it.
  def test_a_body_trickled_a_byte_at_a_time_is_bounded
    assert_body_bounded(trickle: 0.02)
  end

  # A transfer takes no per-call timeout and REFUSES one rather than accepting it
  # and quietly ignoring it: a database runs to gigabytes and minutes, so any
  # bound that suits a JSON call would abandon a healthy download, and a caller
  # who passed one would be told nothing. The option is simply not in the
  # signature, so Ruby refuses it for us - this is what stops it being added.
  def test_a_transfer_refuses_a_per_call_timeout
    path = File.join(Dir.tmpdir, 'internetdata-timeout-refusal.mmdb')
    api = client.database

    assert_raises(ArgumentError) { api.download('bogon_ip_v1', 'mmdb', path, timeout: 1) }
    assert_raises(ArgumentError) { api.download_bytes('bogon_ip_v1', 'mmdb', timeout: 1) }

    refute_path_exists path
  end

  # The other half of the rule above: every call that is NOT a transfer takes the
  # option. Without this, the refusal test would pass just as well on a surface
  # that had never been given a per-call timeout at all.
  def test_every_json_call_takes_a_per_call_timeout
    %i[list metadata checksums downloads download_url].each do |name|
      assert_includes client.database.method(name).parameters, %i[key timeout],
                      "#{name} must take a per-call timeout"
    end
  end

  # Refused where it is set, on the client and per call. Accepted, a negative or
  # anything past 2147483 s ran with no bound at all, since libcurl refuses the
  # option and Ethon ignores the refusal, and NaN, Infinity, 2**63 or a string
  # failed every call with an error from Ruby, FFI or Ethon (measured on 2.3.1).
  def test_a_timeout_curl_cannot_hold_is_refused_where_it_is_set
    calls = stub_api('/api/v2/database/list', 200, { 'databases' => [] })
    [-1, -0.5, Float::NAN, Float::INFINITY, 2_147_484, 2**63, Complex(1, 0), '30', :x, true].each do |value|
      assert_raises(ArgumentError, "client #{value.inspect}") { client(timeout: value) }
      assert_raises(ArgumentError, "per call #{value.inspect}") { client.database.list(timeout: value) }
    end
    assert_empty calls, 'no refused timeout reached the network'

    [0, 0.5, 30, InternetData::Transport::LONGEST_TIMEOUT].each do |value|
      assert_equal [], client(timeout: value).database.list, "client #{value}"
      assert_equal [], client.database.list(timeout: value), "per call #{value}"
    end
  end

  # Through 2.8.5 a failing call read -1 and NaN as no retries, 1.5 as two and
  # Infinity as retrying for good, and raised a raw ArgumentError for a String,
  # nil or true.
  def test_a_retry_count_is_refused_where_it_is_set
    [-1, Float::NAN, 1.5, 2.0, Float::INFINITY, '2', nil, true].each do |value|
      assert_raises(ArgumentError, value.inspect) { InternetData::Client.new(api_key: API_KEY, retries: value) }
    end

    calls = stub_api('/api/v2/database/list', 503, { 'rc' => 'DOWN' })
    assert_raises(InternetData::Error) { InternetData::Client.new(api_key: API_KEY, retries: 2).database.list }
    assert_equal 3, calls.length, 'two retries'
  end

  def test_the_retry_schedule_and_the_longest_retry_after_honored
    throttle = ->(seconds) { InternetData::Error.new(:rate_limited, 'x', status: 429, retry_after_seconds: seconds) }
    delays = (1..4).map { |attempt| InternetData::Retries.delay_for(throttle.call(nil), attempt) }

    assert_equal [0.25, 0.5, 1.0, 2.0], delays, 'the backoff doubles from 250 ms'
    assert_equal 3.0, InternetData::Retries.delay_for(throttle.call(3.0), 4), 'a Retry-After is waited as given'
    assert_equal 0.0, InternetData::Retries.delay_for(throttle.call(0.0), 2), 'and 0 means now'
    assert_equal 2_147_483.647, InternetData::Retries.delay_for(throttle.call(2_147_483.647), 1), 'up to 2**31 - 1 ms'
    assert_equal 0.25, InternetData::Retries.delay_for(throttle.call(2_147_483.648), 1), 'and past it, the backoff'
  end

  # Seconds as digits, or an HTTP date in any of its three forms, and nothing
  # else: through 2.5.2 `Float()` read `0x10` as 16 s, `1_0` as 10 s and `1e3`
  # as 1000 s.
  def test_a_retry_after_is_digits_or_an_http_date
    at = Time.now.utc + 1
    {
      '0x10' => :quota_exceeded, '1_0' => :quota_exceeded, '1e3' => :quota_exceeded, '1e400' => :quota_exceeded,
      '1.5' => :quota_exceeded, '+1' => :quota_exceeded, '-1' => :quota_exceeded, 'tomorrow' => :quota_exceeded,
      '0' => :rate_limited, '120' => :rate_limited, at.httpdate => :rate_limited,
      at.strftime('%A, %d-%b-%y %H:%M:%S GMT') => :rate_limited,
      at.strftime('%a %b %e %H:%M:%S %Y') => :rate_limited,
    }.each do |value, kind|
      stub_api('/api/v2/database/list', 429, { 'rc' => 'RATE_LIMITED' }, { 'Retry-After' => value })
      error = assert_raises(InternetData::Error, value) { client.database.list }

      assert_equal kind, error.kind, "Retry-After #{value.inspect}"
    ensure
      Typhoeus::Expectation.clear
    end
  end

  # Through 2.8.1 `Time.httpdate` read a day past the month's end as the next
  # month's, so `31 Nov` was a throttle until 1 December.
  def test_a_retry_after_date_names_a_real_day
    ['Tue, 31 Nov 2026 10:00:00 GMT', 'Tuesday, 31-Nov-26 10:00:00 GMT', 'Tue Nov 31 10:00:00 2026',
     'Mon, 29 Feb 2027 10:00:00 GMT'].each do |value|
      stub_api('/api/v2/database/list', 429, { 'rc' => 'RATE_LIMITED' }, { 'Retry-After' => value })
      error = assert_raises(InternetData::Error, value) { client.database.list }

      assert_equal :quota_exceeded, error.kind, "Retry-After #{value.inspect}"
    ensure
      Typhoeus::Expectation.clear
    end
  end

  # Honored, 2147484 held the call for 24.8 days, and 9223372036854775807 and
  # 1e400 raised a raw RangeError out of `sleep` (measured on 2.3.1). 1e400 is
  # not seconds from 2.6.0, so 401 digits stand in for it.
  def test_a_retry_after_past_the_bound_is_waited_out_on_the_backoff
    ['2147484', '9223372036854775807', '1' + ('0' * 400)].each do |value|
      Typhoeus.stub("#{BASE_URL}/api/v2/database/list").and_return(
        [json_response(429, { 'rc' => 'RATE_LIMITED' }, 'Retry-After' => value),
         json_response(200, { 'databases' => [] })],
      )
      worker = Thread.new { client(retries: 1).database.list }
      worker.report_on_exception = false

      assert worker.join(5), "Retry-After #{value}: the call waited on the header"
      assert_equal [], worker.value, "Retry-After #{value}: the retry succeeded"
    ensure
      worker&.kill
      Typhoeus::Expectation.clear
    end
  end

  # Through 2.5.1 a proxy's HTML page raised a RuntimeError, a cut-off body a
  # JSON::ParserError and a missing required member an ArgumentError, none of them
  # retried, and an empty or non-object body came back nil as if it were the answer.
  def test_a_2xx_that_is_not_its_answer_is_a_server_error
    bodies = {
      'an HTML page' => ['<html>gateway</html>', { 'Content-Type' => 'text/html' }],
      'a cut-off body' => ['{"databases":[', {}],
      'an empty body' => ['', {}],
      'an array' => ['[]', {}],
      'an object with no member it requires' => ['{}', {}],
    }
    calls = {
      '/api/v2/database/list' => -> { client.database.list },
      '/api/v2/database/metadata' => -> { client.database.metadata('bogon_ip_v1') },
      '/api/v2/database/checksum' => -> { client.database.checksums('bogon_ip_v1', 'mmdb') },
      '/api/v2/database/downloads' => -> { client.database.downloads },
    }
    bodies.each do |name, (body, headers)|
      calls.each do |path, call|
        stub_api(path, 200, body, headers)
        error = assert_raises(InternetData::Error, "#{path}, #{name}") { call.call }

        assert_equal :server_error, error.kind, "#{path}, #{name}: #{error.message}"
        assert_equal 200, error.status, "#{path}, #{name}"
      ensure
        Typhoeus::Expectation.clear
      end
    end
  end

  FAMILY = {
    'base' => 'bogon_ip', 'name' => 'Bogon IP', 'summary' => 's', 'standing' => 'licensed', 'open' => false,
    'license_type' => nil, 'starts' => nil, 'expires' => nil, 'renews_at' => nil, 'notice_due_at' => nil,
    'versions' => [{ 'id' => 'bogon_ip_v1', 'version' => 1, 'summary' => 'v1', 'formats' => %w[csvgz] }],
  }.freeze
  METADATA = {
    'id' => 'bogon_ip_v1', 'updated' => '2026-09-04', 'entries' => 42,
    'schema' => { 'csvgz' => [{ 'name' => 'ip', 'type' => 'string' }] }, 'size' => { 'csvgz' => 760 },
  }.freeze
  DOWNLOAD = {
    'dataset_id' => 'bogon_ip_v1', 'format' => 'csvgz', 'outcome' => 'ok', 'sample' => true, 'open' => true,
    'bytes' => 760, 'http_status' => 302, 'apikey_id' => nil, 'client_ip' => nil, 'user_agent' => nil,
    'created' => '2026-09-04T10:00:00Z',
  }.freeze

  # The generated reader converts with `to_i` and `to_s`, so through 2.6.3 a
  # version of "x" came back as 0 and one of "3" as 3, handed back as the answer.
  def test_a_member_of_the_wrong_type_is_a_retried_server_error
    version = FAMILY['versions'].first
    answers = {
      'a version of "x"' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('versions' => [version.merge('version' => 'x')])] }],
      'a version of "3"' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('versions' => [version.merge('version' => '3')])] }],
      'a base of 7' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('base' => 7)] }],
      'open as "false"' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('open' => 'false')] }],
      'a format of 1' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('versions' => [version.merge('formats' => [1])])] }],
      'entries of "42"' => ['/api/v2/database/metadata', METADATA.merge('entries' => '42')],
      'a size of "760"' => ['/api/v2/database/metadata', METADATA.merge('size' => { 'csvgz' => '760' })],
      # The spec's sample row is an object, and through 2.8.5 any row came back.
      'a sample row of 1' => ['/api/v2/database/metadata', METADATA.merge('sample' => { 'csvgz' => [1] })],
      'a sample row of "x"' => ['/api/v2/database/metadata', METADATA.merge('sample' => { 'csvgz' => ['x'] })],
      'a sample row of []' => ['/api/v2/database/metadata', METADATA.merge('sample' => { 'csvgz' => [[]] })],
      'a sample row of true' => ['/api/v2/database/metadata', METADATA.merge('sample' => { 'csvgz' => [true] })],
      'an md5 of 7' => ['/api/v2/database/checksum', { 'checksums' => CHECKSUMS.merge('md5' => 7) }],
      'bytes of "760"' => ['/api/v2/database/downloads', { 'downloads' => [DOWNLOAD.merge('bytes' => '760')] }],
      # Through 2.8.2 Date.parse and Time.parse made a date of each of these.
      'an updated of "monday"' => ['/api/v2/database/metadata', METADATA.merge('updated' => 'monday')],
      'an updated of "Oct 5"' => ['/api/v2/database/metadata', METADATA.merge('updated' => 'Oct 5')],
      'an updated with a time' => ['/api/v2/database/metadata', METADATA.merge('updated' => '2026-09-04T10:00:00Z')],
      'a starts of "10:00"' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('starts' => '10:00')] }],
      'a starts on 30 February' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('starts' => '2026-02-30T00:00:00Z')] }],
      'a starts at 24:00' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('starts' => '2026-09-04T24:00:00Z')] }],
      'a starts with no zone' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('starts' => '2026-09-04T10:00:00')] }],
      'a created of "Oct 5"' => ['/api/v2/database/downloads', { 'downloads' => [DOWNLOAD.merge('created' => 'Oct 5')] }],
    }
    calls = {
      '/api/v2/database/list' => ->(c) { c.database.list },
      '/api/v2/database/metadata' => ->(c) { c.database.metadata('bogon_ip_v1') },
      '/api/v2/database/checksum' => ->(c) { c.database.checksums('bogon_ip_v1', 'csvgz') },
      '/api/v2/database/downloads' => ->(c) { c.database.downloads },
    }
    answers.each do |name, (path, body)|
      sent = stub_api(path, 200, body)
      error = assert_raises(InternetData::Error, name) { calls.fetch(path).call(client(retries: 1)) }

      assert_equal :server_error, error.kind, "#{name}: #{error.message}"
      assert_equal 200, error.status, name
      assert_equal 2, sent.length, "#{name}: retried"
    ensure
      Typhoeus::Expectation.clear
    end
  end

  # Through 2.8.1 a null list entry came back as nil, a required list sent as
  # null as nil, and a size of null as 0, each handed back as the answer.
  def test_a_null_the_spec_does_not_allow_is_a_retried_server_error
    version = FAMILY['versions'].first
    answers = {
      'a null family' => ['/api/v2/database/list', { 'databases' => [FAMILY, nil] }],
      'databases of null' => ['/api/v2/database/list', { 'databases' => nil }],
      'versions of null' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('versions' => nil)] }],
      'a null version' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('versions' => [nil])] }],
      'formats of null' => ['/api/v2/database/list', { 'databases' => [FAMILY.merge('versions' => [version.merge('formats' => nil)])] }],
      'a null column' => ['/api/v2/database/metadata', METADATA.merge('schema' => { 'csvgz' => [nil] })],
      'a null sample row' => ['/api/v2/database/metadata', METADATA.merge('sample' => { 'csvgz' => [nil] })],
      'a size of null' => ['/api/v2/database/metadata', METADATA.merge('size' => { 'csvgz' => nil })],
      'downloads of null' => ['/api/v2/database/downloads', { 'downloads' => nil }],
      'a null download' => ['/api/v2/database/downloads', { 'downloads' => [nil] }],
    }
    calls = {
      '/api/v2/database/list' => ->(c) { c.database.list },
      '/api/v2/database/metadata' => ->(c) { c.database.metadata('bogon_ip_v1') },
      '/api/v2/database/downloads' => ->(c) { c.database.downloads },
    }
    answers.each do |name, (path, body)|
      sent = stub_api(path, 200, body)
      error = assert_raises(InternetData::Error, name) { calls.fetch(path).call(client(retries: 1)) }

      assert_equal :server_error, error.kind, "#{name}: #{error.message}"
      assert_equal 200, error.status, name
      assert_equal 2, sent.length, "#{name}: retried"
    ensure
      Typhoeus::Expectation.clear
    end
  end

  # The API sends such a member null when it has nothing to say, never leaves it
  # out: read as nil, a key's `expires` left out says the key never expires.
  def test_a_required_member_that_may_be_null_reads_as_null_and_is_refused_left_out
    entitlement = {
      'org_id' => 'o', 'apikey' => { 'id' => 'a', 'expires' => nil, 'allowed_cidrs' => [] },
      'plan' => { 'key' => 'free', 'name' => 'Free', 'tier' => 'free' },
      'usage' => { 'requests' => 1, 'quota' => 2, 'hard_limit' => nil,
                   'window_start' => '2026-11-13T00:00:00Z', 'window_end' => '2026-11-14T00:00:00Z' },
    }
    [
      ['/api/v1/entitlement', entitlement, %w[apikey], %w[expires], ->(c) { c.my_entitlement.apikey }],
      ['/api/v1/entitlement', entitlement, %w[usage], %w[hard_limit], ->(c) { c.my_entitlement.usage }],
      ['/api/v2/database/list', { 'databases' => [FAMILY] }, ['databases', 0],
       %w[license_type starts expires renews_at notice_due_at], ->(c) { c.database.list.first }],
      ['/api/v2/database/downloads', { 'downloads' => [DOWNLOAD] }, ['downloads', 0],
       %w[bytes http_status apikey_id client_ip user_agent], ->(c) { c.database.downloads.first }],
    ].each do |path, body, holder, members, read|
      members.each do |member|
        served = Marshal.load(Marshal.dump(body))
        served.dig(*holder)[member] = nil
        stub_api(path, 200, served)

        assert_nil read.call(client).public_send(member), "#{member}: null"

        Typhoeus::Expectation.clear
        served.dig(*holder).delete(member)
        sent = stub_api(path, 200, served)
        error = assert_raises(InternetData::Error, "#{member}: left out") { read.call(client(retries: 1)) }

        assert_equal :server_error, error.kind, member
        assert_includes error.message, "#{member} is missing"
        assert_equal 2, sent.length, "#{member}: retried"
        Typhoeus::Expectation.clear
      end
    end
  end

  # Transport::REQUIRED is the spec's `required` for every model a database
  # call reads, and the null check stands on no list entry or map value being
  # nullable there.
  def test_the_required_members_are_the_specs
    spec = YAML.safe_load_file(File.expand_path('../spec/openapi.yaml', __dir__))
    inline = ->(path) { spec.dig('paths', path, 'get', 'responses', '200', 'content', 'application/json', 'schema') }
    schemas = spec.dig('components', 'schemas').merge(
      'DatabaseList' => inline.call('/api/v2/database/list'),
      'DownloadList' => inline.call('/api/v2/database/downloads'),
      'DatabaseChecksumsResponse' => inline.call('/api/v2/database/checksum'),
    )
    models = InternetData.constants.map { |name| InternetData.const_get(name) }.select do |model|
      model.is_a?(Class) && model.respond_to?(:openapi_types) && model != InternetData::ErrorEnvelope &&
        !InternetData::OauthApi::REQUIRED.key?(model)
    end

    assert_equal models.map { |m| m.name.split('::').last }.sort, InternetData::Transport::REQUIRED.keys.sort
    InternetData::Transport::REQUIRED.each do |name, members|
      schema = schemas.fetch(name)

      assert_equal schema.fetch('required', []).sort, members.map(&:to_s).sort, name
      schema.fetch('properties').each do |member, property|
        [property['items'], property['additionalProperties'], property.dig('additionalProperties', 'items')].compact.each do |inner|
          refute inner['nullable'], "#{name}.#{member}: a nullable entry"
        end
      end
    end
  end

  def test_every_member_of_the_right_type_reads
    {
      '/api/v2/database/list' => [{ 'databases' => [FAMILY] }, ->(c) { c.database.list.first.versions.first.version }, 1],
      '/api/v2/database/metadata' => [METADATA, ->(c) { c.database.metadata('bogon_ip_v1').entries }, 42],
      '/api/v2/database/downloads' => [{ 'downloads' => [DOWNLOAD] }, ->(c) { c.database.downloads.first.bytes }, 760],
    }.each do |path, (body, read, expected)|
      stub_api(path, 200, body)

      assert_equal expected, read.call(client), path
    ensure
      Typhoeus::Expectation.clear
    end
  end

  # The forms the API sends: a date-time with milliseconds and Z, an offset, and a
  # full-date. And RFC 3339 allows a lowercase t and z, which 2.8.4 refused.
  def test_rfc3339_dates_read
    family = FAMILY.merge('starts' => '2026-09-04T10:00:00.123Z', 'expires' => '2027-09-04T10:00:00+05:30')
    lower = FAMILY.merge('starts' => '2026-09-04t10:00:00.5z')
    [
      ['/api/v2/database/list', { 'databases' => [family] }, ->(c) { c.database.list.first.starts.utc.iso8601(3) }, '2026-09-04T10:00:00.123Z'],
      ['/api/v2/database/list', { 'databases' => [lower] }, ->(c) { c.database.list.first.starts.utc.iso8601(1) }, '2026-09-04T10:00:00.5Z'],
      ['/api/v2/database/downloads', { 'downloads' => [DOWNLOAD.merge('created' => '2026-09-04t10:00:00z')] },
       ->(c) { c.database.downloads.first.created.utc.iso8601 }, '2026-09-04T10:00:00Z'],
      ['/api/v2/database/metadata', METADATA.merge('updated' => '2024-02-29'), ->(c) { c.database.metadata('bogon_ip_v1').updated.iso8601 }, '2024-02-29'],
    ].each do |path, body, read, expected|
      stub_api(path, 200, body)

      assert_equal expected, read.call(client), expected
    ensure
      Typhoeus::Expectation.clear
    end
  end

  def test_a_2xx_that_is_not_its_answer_is_retried
    calls = stub_api('/api/v2/database/list', 200, '<html>gateway</html>', 'Content-Type' => 'text/html')

    assert_raises(InternetData::Error) { client(retries: 1).database.list }
    assert_equal 2, calls.length
  end

  private

  # Each call's per-call bound (0.3 s) fires first, then the same call with no
  # override waits for the client's own (1 s), and the elapsed time says which
  # one fired rather than the stall ending on its own.
  def assert_body_bounded(pace)
    Typhoeus::Config.block_connection = false
    origin = Origin.new(body: '', json_pace: pace)
    slow = InternetData::Client.new(base_url: origin.base_url, api_key: API_KEY, retries: 0, timeout: 1)
    per_call = {
      list: -> { slow.database.list(timeout: 0.3) },
      metadata: -> { slow.database.metadata('bogon_ip_v1', timeout: 0.3) },
      checksums: -> { slow.database.checksums('bogon_ip_v1', 'mmdb', timeout: 0.3) },
      downloads: -> { slow.database.downloads(limit: 5, timeout: 0.3) },
      # Minting a link is an ordinary JSON call, so it takes the bound; the
      # transfer that link is for is the one that must not.
      download_url: -> { slow.database.download_url('bogon_ip_v1', 'mmdb', timeout: 0.3) },
      oauth_exchange: -> { slow.oauth.exchange_device_code('cli', 'mo_dc_x', timeout: 0.3) },
    }
    client_bound = {
      list: -> { slow.database.list },
      metadata: -> { slow.database.metadata('bogon_ip_v1') },
      downloads: -> { slow.database.downloads(limit: 5) },
      oauth_metadata: -> { slow.oauth.metadata },
    }

    per_call.each { |name, call| assert_times_out(name, call, 0.25..0.9) }
    client_bound.each { |name, call| assert_times_out(name, call, 0.9..2.5) }
  ensure
    origin&.stop
  end

  def assert_times_out(name, call, window)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    error = assert_raises(InternetData::Error, name) { call.call }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_equal :network, error.kind, "#{name}: #{error.message}"
    assert error.retryable?, "#{name}: a timeout is a transport failure, and worth retrying"
    assert_includes window, elapsed, "#{name} settled after #{elapsed.round(2)}s"
  end
end
