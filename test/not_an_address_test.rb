# frozen_string_literal: true

# Text that is no IP address is refused before anything is sent, and the error never repeats it: a visitor
# may have written it, into a forwarded header say, and the message is what gets logged.

require_relative 'test_helper'

class NotAnAddressTest < Minitest::Test
  include TestHelper

  CASES = TestHelper::CORPUS.fetch('notAddresses')
  MESSAGE = 'not an IP address: look up an AS with lookup_asn, and a domain with lookup_domain'

  def setup
    Typhoeus::Config.block_connection = true
    @calls = []
    # Answers whatever it is asked, as the API does for `myip`.
    Typhoeus.stub(%r{\A#{Regexp.escape(BASE_URL)}/}).and_return do |request|
      @calls << request.url
      json_response(200, answer('45.83.91.1'))
    end
    @client = InternetData::Client.new(api_key: API_KEY, cache: false, retries: 2)
  end

  def teardown
    Typhoeus::Config.block_connection = false
    Typhoeus::Expectation.clear
  end

  def test_lookup_refuses_every_shared_text_and_never_repeats_it
    expect = CASES.fetch('expect')
    CASES.fetch('texts').each do |text|
      error = assert_raises(InternetData::Error, text.inspect) { @client.lookup(text) }

      assert_equal expect['kind'], error.kind.to_s, text.inspect
      assert_equal expect['retryable'], error.retryable?, text.inspect
      assert_nil error.status, text.inspect
      assert error.message.start_with?(expect['messageStarts']), "#{text.inspect}: #{error.message}"
      assert_equal MESSAGE, error.message, "#{text.inspect}: the text given is no part of it"
    end
    assert_equal expect['requests'], @calls.length, @calls.inspect
  end

  def test_a_bracketed_address_or_one_in_utf16_is_refused_unsent
    ['[2606:4700:4700::1111]', '8.8.8.8'.encode(Encoding::UTF_16LE), '8.8.8.8'.encode(Encoding::UTF_16)].each do |ip|
      error = assert_raises(InternetData::Error, ip.inspect) { @client.lookup(ip) }

      assert_equal MESSAGE, error.message, ip.inspect
    end
    assert_empty @calls
    assert @client.lookup('[::1]').bogon?, 'a bracketed bogon is still answered here'
  end

  # Read as the address it carries, or each way of writing it is one the API reads and this library refuses.
  def test_the_spelling_ipaddr_refuses_is_the_address_it_carries
    ['::0:0:0:0:ffff:8.8.8.8', '::00:0:0:0:FFFF:8.8.8.8'].each { |ip| @client.lookup(ip) }

    assert_equal ["#{BASE_URL}/8.8.8.8"] * 2, @calls
    assert @client.lookup('::0:0:0:0:ffff:10.0.0.1').bogon?
    assert @client.lookup('::1:2:3:4:5:1.2.3.4').bogon?, 'read as an address, and a reserved one'
    assert_equal 2, @calls.length, 'and a bogon is answered here'
  end

  def test_a_batch_entry_refused_here_does_not_repeat_its_text_either
    broken = "visitor \xff wrote".b
    got = @client.lookup_batch([broken])

    assert_equal [:bad_request, MESSAGE], [got[broken].kind, got[broken].message]
    assert_empty @calls
  end
end
