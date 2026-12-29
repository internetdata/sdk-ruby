# frozen_string_literal: true

# A base URL that holds a login, beside an API key: the key is what every API request carries, alone. A password
# that ends the host early refuses the base URL.

require_relative 'test_helper'

class BaseUrlLoginTest < Minitest::Test
  include TestHelper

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

  def test_a_base_url_whose_password_ends_the_host_early_is_refused_and_nothing_is_sent
    sent = []
    Typhoeus.stub(/.*/).and_return { |request| sent << request.url && json_response(200, {}) }
    cases = TestHelper::CORPUS['baseUrlLogin']
    more = ['https://alice:123/4@internetdata', 'https://alice:123/a/@b:c@h', 'https://h.test/v1?x=@y']

    (cases['refused'] + more).each do |url|
      [{}, { api_key: API_KEY }].each do |options|
        error = assert_raises(ArgumentError, url) { InternetData::Client.new(base_url: url, **options) }
        said = error.full_message(highlight: false)
        assert_match(/base_url/, error.message)
        %w[alice 123 456 api.internetdata.io h.test].each { |part| refute_includes error.message, part, url }
        refute_includes said, url
      end
    end
    (cases['accepted'] + ['https://proxy.example.test/v1/@edge']).each do |url|
      assert_instance_of InternetData::Client, InternetData::Client.new(base_url: url), url
    end
    assert_empty sent
  end
end
