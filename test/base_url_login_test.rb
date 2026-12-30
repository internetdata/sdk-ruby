# frozen_string_literal: true

# A base URL that holds a login. Beside an API key, the key is what every API request carries, alone; without one the
# login is, to the base URL's own host alone. A password that ends the host early refuses the base URL.

require_relative 'test_helper'
require 'internetdata/middleware'

class BaseUrlLoginTest < Minitest::Test
  include TestHelper

  BASIC = "Basic #{['user:pass'].pack('m0')}".freeze

  def setup
    Typhoeus::Expectation.clear
  end

  def teardown
    Typhoeus::Expectation.clear
    @socket&.close
  end

  # Records each request's path and every Authorization line it carried.
  def origin
    @seen = []
    @socket = TCPServer.new('127.0.0.1', 0)
    port = @socket.addr[1]
    Thread.new do
      loop do
        connection = @socket.accept
        path = connection.gets.split[1][/\A[^?]*/]
        lines = []
        length = 0
        while (line = connection.gets) && line != "\r\n"
          lines << line.strip if line.match?(/\Aauthorization:/i)
          length = line.split(':', 2).last.to_i if line.match?(/\Acontent-length:/i)
        end
        connection.read(length) if length.positive?
        @seen << [path, lines]
        connection.print(reply(path, port))
        connection.close
      end
    rescue IOError, Errno::EBADF
      nil
    end
    "http://user:pass@127.0.0.1:#{port}"
  end

  def reply(path, port)
    if path == '/api/v2/database/download'
      return "HTTP/1.1 302 X\r\nLocation: http://127.0.0.1:#{port}/blob\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
    end

    body = case path
           when '/batch' then JSON.generate({ 'results' => { '45.83.91.1' => answer('45.83.91.1') }, 'errors' => {} })
           when '/api/v2/database/list' then JSON.generate({ 'databases' => [] })
           else JSON.generate(answer('45.83.91.1'))
           end
    "HTTP/1.1 200 X\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n" \
      "Connection: close\r\n\r\n#{body}"
  end

  def test_the_key_is_the_one_authorization_of_every_api_request
    client = InternetData::Client.new(base_url: origin, api_key: API_KEY, cache: false, retries: 0)

    client.lookup('45.83.91.1')
    client.lookup_batch(['45.83.91.1'])
    client.database.list
    client.database.download_url('bogon_ip_v1', 'mmdb')

    assert_equal ['/45.83.91.1', '/batch', '/api/v2/database/list', '/api/v2/database/download'], @seen.map(&:first)
    assert_equal [["Authorization: Bearer #{API_KEY}"]] * 4, @seen.map(&:last)
  end

  def test_without_a_key_every_api_request_carries_the_login_and_a_transfer_none
    client = InternetData::Client.new(base_url: origin, cache: false, retries: 0)

    client.lookup('45.83.91.1')
    client.lookup_batch(['45.83.91.1'])
    client.database.list
    client.database.download_bytes('bogon_ip_v1', 'mmdb')

    assert_equal ['/45.83.91.1', '/batch', '/api/v2/database/list', '/api/v2/database/download', '/blob'],
                 @seen.map(&:first)
    assert_equal [["Authorization: #{BASIC}"]] * 4 + [[]], @seen.map(&:last)
  end

  # Every request a stub sees, as its URL and its Authorization value.
  def sent_by(base_url, **options)
    Typhoeus::Expectation.clear
    sent = []
    Typhoeus.stub(/.*/).and_return do |request|
      sent << [request.url, request.options[:headers]['Authorization']]
      json_response(503, { 'error' => 'down' })
    end
    client = InternetData::Client.new(base_url: base_url, retries: 0, **options)
    calls = [
      -> { client.my_ip }, -> { client.lookup_asn(13_335) }, -> { client.lookup_domain('example.com') },
      -> { client.my_entitlement }, -> { client.oauth.metadata }, -> { client.oauth.revoke('id', 'token') },
    ]
    calls.each { |call| assert_raises(InternetData::Error, &call) }
    sent
  end

  def test_the_login_is_not_sent_to_a_sign_in_host_derived_from_the_base_url
    %w[api.example.test api-eu.example.test].each do |host|
      sent = sent_by("https://user:pass@#{host}")

      assert_equal [BASIC] * 4 + [nil, nil], sent.map(&:last), host
      assert(sent.last(2).none? { |url, _| url.include?(host) }, host)
      assert(sent.none? { |url, _| url.include?('user') })
    end
  end

  def test_a_gateway_that_signs_in_through_itself_gets_its_login_and_never_the_key
    assert_equal [BASIC] * 6, sent_by('https://user:pass@gateway.example.test/v1').map(&:last)
    assert_equal ["Bearer #{API_KEY}"] * 4 + [BASIC] * 2,
                 sent_by('https://user:pass@gateway.example.test/v1', api_key: API_KEY).map(&:last)
  end

  def test_a_percent_encoded_login_is_sent_decoded_and_an_empty_one_is_none
    assert_equal "Basic #{['u@x:p+/ w'].pack('m0')}",
                 sent_by('https://u%40x:p+%2F%20w@gateway.example.test').first.last
    assert_equal "Basic #{['onlyuser:'].pack('m0')}", sent_by('https://onlyuser@gateway.example.test').first.last
    assert_nil sent_by('https://:@gateway.example.test').first.last
    assert_nil sent_by('https://gateway.example.test').first.last
  end

  def test_a_port_no_request_can_go_to_is_refused_where_the_base_url_is_set
    %w[http://127.0.0.1:0 http://127.0.0.1:65536 http://[::1]:70000 https://proxy.example.test:99999999999999999999]
      .each do |url|
      error = assert_raises(ArgumentError, url) { InternetData::Client.new(base_url: url) }

      assert_equal 'base_url must be an http(s) URL with a port from 1 to 65535', error.message
      assert_raises(ArgumentError, url) do
        InternetData::Middleware::Core.new(->(_request) {}, api_key: API_KEY, base_url: url)
      end
    end
    # An empty port is the scheme's own.
    %w[http://127.0.0.1:1 http://127.0.0.1:65535 http://127.0.0.1: https://proxy.example.test:/v1].each do |url|
      assert_instance_of InternetData::Client, InternetData::Client.new(base_url: url), url
    end
  end

  def test_a_base_url_whose_password_ends_the_host_early_is_refused_and_nothing_is_sent
    sent = []
    Typhoeus.stub(/.*/).and_return { |request| sent << request.url && json_response(200, {}) }
    cases = TestHelper::CORPUS['baseUrlLogin']
    more = ['https://alice:123/4@internetdata', 'https://alice:123/456/@localhost/v1', 'https://alice:123//@gateway',
            'https://h.test/v1?x=@y', 'https://h.test/v1/@edge']

    (cases['refused'] + more).each do |url|
      [{}, { api_key: API_KEY }].each do |options|
        error = assert_raises(ArgumentError, url) { InternetData::Client.new(base_url: url, **options) }
        said = error.full_message(highlight: false)
        assert_match(/base_url/, error.message)
        %w[alice 123 456 api.internetdata.io h.test].each { |part| refute_includes error.message, part, url }
        refute_includes said, url
      end
    end
    cases['accepted'].each do |url|
      assert_instance_of InternetData::Client, InternetData::Client.new(base_url: url), url
    end
    assert_empty sent
  end
end
