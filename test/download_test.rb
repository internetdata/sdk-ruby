# frozen_string_literal: true

# The database transfer, exercised against a real HTTP origin rather than a stub.
# These methods exist to answer what curl does with a 302 and with a body too
# large to hold, and a stub exercises neither.

require 'digest'
require 'fileutils'
require 'tmpdir'

require_relative 'test_helper'

class DownloadTest < Minitest::Test
  # A signed link must not come out of an error: not its message, nor its cause's, which a logger prints too.
  def test_an_answer_that_is_no_redirect_leaves_the_link_out_of_the_error_and_its_cause
    link = 'https://storage.example/db?X-Signature=s3cretsig'
    answers = [301, 303, 307, 308, 403, 500].map { |status| [status, "Location: #{link}\r\n"] }
    answers << [302, "Location: #{link}\r\nLocation: \r\n"]
    answers.each do |status, headers|
      server = TCPServer.new('127.0.0.1', 0)
      serving = Thread.new do
        connection = server.accept
        nil while (line = connection.gets) && line != "\r\n"
        connection.print("HTTP/1.1 #{status} X\r\n#{headers}Content-Length: 0\r\nConnection: close\r\n\r\n")
        connection.close
      end
      client = InternetData::Client.new(api_key: 'k', base_url: "http://127.0.0.1:#{server.addr[1]}", retries: 0)

      error = assert_raises(InternetData::Error, status.to_s) { client.database.download_url('a', 'mmdb') }

      serving.join
      server.close
      refute_includes error.full_message(highlight: false), 's3cretsig', status.to_s
      assert_nil error.cause, status.to_s
    end
  end

  # curl keeps the 3xx as the status of a redirect it could not follow, which is the transfer failing
  # rather than object storage refusing the link.
  def test_a_redirect_from_storage_that_cannot_be_followed_is_a_retried_network_error
    closed = TCPServer.new('127.0.0.1', 0)
    dead = "http://127.0.0.1:#{closed.addr[1]}/db?X-Signature=s3cretsig"
    closed.close
    cases = [[301, dead, :network, nil], [302, dead, :network, nil],
             [307, 'http://nowhere.invalid/db?X-Signature=s3cretsig', :network, nil],
             # No Location to follow: that is storage's own answer.
             [302, nil, :server_error, 302]]
    cases.each do |status, target, kind, served|
      server = TCPServer.new('127.0.0.1', 0)
      asked = []
      serving = Thread.new do
        loop do
          connection = server.accept
          path = connection.gets.split[1]
          nil while (line = connection.gets) && line != "\r\n"
          asked << path[/\A[^?]*/]
          code, to = if path.start_with?('/api/')
                       [302, "http://127.0.0.1:#{server.addr[1]}/blob?X-Signature=s3cretsig"]
                     else
                       [status, target]
                     end
          location = to.nil? ? '' : "Location: #{to}\r\n"
          connection.print("HTTP/1.1 #{code} X\r\n#{location}Content-Length: 4\r\nConnection: close\r\n\r\nmove")
          connection.close
        end
      end
      client = InternetData::Client.new(api_key: 'k', base_url: "http://127.0.0.1:#{server.addr[1]}", retries: 1)

      error = assert_raises(InternetData::Error, status.to_s) { client.database.download_bytes('a', 'mmdb') }

      assert_equal kind, error.kind, "#{status} #{target}: #{error.message}"
      served.nil? ? assert_nil(error.status) : assert_equal(served, error.status)
      assert_equal %w[/api/v2/database/download /blob /blob], asked, status.to_s
      refute_includes error.full_message(highlight: false), 's3cretsig', status.to_s
    ensure
      serving&.kill
      server&.close
    end
  end

  include TestHelper

  BLOB = 'a whole database, gzipped in real life'
  MIB = 1024 * 1024

  def setup
    @dir = Dir.mktmpdir('internetdata-download-')
  end

  def teardown
    @origin&.stop
    FileUtils.remove_entry(@dir)
  end

  def test_download_follows_the_redirect_and_writes_the_file
    downloader = origin_client
    path = File.join(@dir, 'bogon_ip_v1.csv.gz')

    written = downloader.database.download('bogon_ip_v1', 'csvgz', path)

    assert_equal BLOB.bytesize, written
    assert_equal BLOB, File.binread(path)
    refute_path_exists "#{path}.part", 'the .part file outlived a successful transfer'
    assert_equal ['/api/v2/database/download', '/blob'], @origin.paths
  end

  def test_download_bytes_agrees_with_the_streamed_copy
    downloader = origin_client
    path = File.join(@dir, 'bogon_ip_v1.csv.gz')
    downloader.database.download('bogon_ip_v1', 'csvgz', path)

    bytes = downloader.database.download_bytes('bogon_ip_v1', 'csvgz')

    assert_equal Encoding::BINARY, bytes.encoding
    assert_equal File.binread(path), bytes
    assert_equal Digest::SHA256.hexdigest(File.binread(path)), Digest::SHA256.hexdigest(bytes)
  end

  def test_a_build_goes_on_the_download_request_and_none_without_one
    downloader = origin_client
    named = '20261105.0t53s5'

    downloader.database.download_url('bogon_ip_v1', 'csvgz', build: named)
    downloader.database.download_bytes('bogon_ip_v1', 'csvgz', build: named)
    downloader.database.download('bogon_ip_v1', 'csvgz', File.join(@dir, 'built.csv.gz'), build: named)
    downloader.database.download_url('bogon_ip_v1', 'csvgz', build: '')
    downloader.database.download_bytes('bogon_ip_v1', 'csvgz')

    asked = @origin.instance_variable_get(:@seen).select { |r| r[:path] == '/api/v2/database/download' }
    queries = asked.map { |r| URI.decode_www_form(URI(r[:target]).query).to_h }
    with_build = { 'id' => 'bogon_ip_v1', 'format' => 'csvgz', 'build' => named }
    live = { 'id' => 'bogon_ip_v1', 'format' => 'csvgz' }
    assert_equal [with_build, with_build, with_build, live, live], queries
  end

  def test_a_build_that_is_no_string_or_a_transfer_given_a_timeout_is_refused_with_nothing_sent
    downloader = origin_client

    assert_raises(ArgumentError) { downloader.database.download_url('bogon_ip_v1', 'csvgz', build: 20_261_105) }
    assert_raises(ArgumentError) { downloader.database.download_bytes('bogon_ip_v1', 'csvgz', build: :x) }
    assert_raises(ArgumentError) { downloader.database.download_bytes('bogon_ip_v1', 'csvgz', timeout: 5) }
    assert_empty @origin.paths
  end

  def test_a_gone_build_is_a_bad_request_asked_once
    downloader = origin_client(retries: 2, mint_status: 410)

    err = assert_raises(InternetData::Error) do
      downloader.database.download_url('bogon_ip_v1', 'csvgz', build: '20261029.aaaaaa')
    end
    assert_equal :bad_request, err.kind
    refute_predicate err, :retryable?
    assert_equal ['/api/v2/database/download'], @origin.paths
  end

  # The key authorizes the API call that mints the link. The link is presigned
  # and authorizes itself, so forwarding the key on would hand a credential to a
  # host that has no business seeing it.
  def test_the_api_key_reaches_the_api_and_never_object_storage
    downloader = origin_client

    downloader.database.download_bytes('bogon_ip_v1', 'csvgz')

    minted = @origin.request('/api/v2/database/download')
    assert_equal "Bearer #{API_KEY}", minted[:headers]['authorization']

    fetched = @origin.request('/blob')
    refute_includes fetched[:target], API_KEY, 'the key was put in the object storage URL'
    fetched[:headers].each do |name, value|
      refute_includes value, API_KEY, "the key was sent to object storage as #{name}"
    end
  end

  # The assertion that matters most: a body far larger than any sane buffer has
  # to move through the process without ever being resident. Published databases
  # reach 5.34 GiB.
  #
  # Half the payload, not the eighth a compiled SDK can hold to. Streaming in
  # Ruby is not free of garbage: curl hands each 16 KB chunk over as a fresh
  # String, and absorbing that allocation rate grows the GC arena sub-linearly,
  # so a tighter ceiling fails for reasons that have nothing to do with
  # buffering.
  def test_a_large_body_is_streamed_not_buffered
    skip 'peak RSS is only readable through /proc' if peak_rss.nil?

    size = 512 * MIB
    downloader = origin_client(blob_bytes: size)
    before = peak_rss
    written = downloader.database.download('bogon_ip_v1', 'csvgz', File.join(@dir, 'big'))
    grew = peak_rss - before

    assert_equal size, written
    # Peak resident, not the live heap: an implementation that buffers frees the
    # buffer at the end of the call but cannot hide having held it.
    assert_operator grew, :<=, size / 2,
                    "peak RSS grew #{grew / MIB} MiB for a #{size / MIB} MiB body, so it was held"
  end

  # Nothing bounds the size of an object storage error page, so a refusal is
  # classified on the status with the body left unread. The origin promises a
  # page far larger than any socket buffer; the client hanging up before it
  # arrives is what shows the page was never taken.
  def test_object_storage_refusing_the_link_is_typed_with_its_page_left_unread
    page = 64 * MIB
    downloader = origin_client(blob_status: 403, blob_bytes: page)

    error = assert_raises(InternetData::Error) { downloader.database.download_bytes('bogon_ip_v1', 'csvgz') }

    assert_equal :forbidden, error.kind
    assert_equal 403, error.status
    refute error.retryable?
    assert_includes error.message, 'object storage refused the download link'
    assert_operator @origin.request('/blob')[:sent], :<, page,
                    'the whole refusal page was read before it was classified'
  end

  # A truncated file that looks complete is worse than no file: the next run
  # reads it as a whole database. The bytes land beside the destination and the
  # name only appears on success.
  def test_a_transfer_that_dies_part_way_leaves_nothing_at_the_destination
    downloader = origin_client(blob_bytes: 4 * MIB, die_after: MIB)
    path = File.join(@dir, 'bogon_ip_v1.csv.gz')

    error = assert_raises(InternetData::Error) { downloader.database.download('bogon_ip_v1', 'csvgz', path) }

    assert_equal :network, error.kind
    refute_path_exists path, 'a short file was left where a whole database should be'
    refute_path_exists "#{path}.part", 'the partial file survived a failed transfer'
  end

  def test_a_truncated_transfer_fails_for_download_bytes_too
    downloader = origin_client(blob_bytes: 4 * MIB, die_after: MIB)

    error = assert_raises(InternetData::Error) { downloader.database.download_bytes('bogon_ip_v1', 'csvgz') }

    assert_equal :network, error.kind
  end

  # Object storage failing before any byte arrives is an outage like any other,
  # and the retries the client was given apply to it.
  def test_object_storage_failing_before_the_body_is_retried
    client = origin_client(retries: 2, blob_failures: 1)
    path = File.join(@dir, 'bogon_ip_v1.csv.gz')

    written = client.database.download('bogon_ip_v1', 'csvgz', path)

    assert_equal ['/api/v2/database/download', '/blob', '/blob'], @origin.paths
    assert_equal BLOB.bytesize, written
    assert_equal BLOB, File.binread(path)
  end

  # Once bytes have been handed over they cannot be taken back, so a body that
  # dies part way is not fetched a second time, however many retries remain.
  def test_a_body_that_dies_part_way_is_not_fetched_again
    %i[download download_bytes].each do |method|
      client = origin_client(retries: 3, blob_bytes: 4 * MIB, die_after: MIB)
      args = method == :download ? [File.join(@dir, 'once.csv.gz')] : []

      error = assert_raises(InternetData::Error) do
        client.database.public_send(method, 'bogon_ip_v1', 'csvgz', *args)
      end

      assert_equal ['/api/v2/database/download', '/blob'], @origin.paths, method
      assert_equal :network, error.kind, method
      @origin.stop
    end
  end

  # The half of the .part guard a cleanup step cannot fake: a destination opened
  # directly is truncated before the first byte arrives, so yesterday's good copy
  # is gone whether or not the refresh then succeeds.
  def test_a_failed_refresh_leaves_the_previous_copy_intact
    downloader = origin_client(blob_bytes: 4 * MIB, die_after: MIB)
    path = File.join(@dir, 'bogon_ip_v1.csv.gz')
    File.binwrite(path, 'yesterday')

    assert_raises(InternetData::Error) { downloader.database.download('bogon_ip_v1', 'csvgz', path) }

    assert_path_exists path, 'the failed refresh took yesterdays copy with it'
    assert_equal 'yesterday', File.binread(path)
  end

  # An unlicensed database is refused by the API, before any link is minted. It
  # is a client error, so the retry schedule must not touch it.
  def test_an_unlicensed_database_is_forbidden_and_asked_for_exactly_once
    downloader = origin_client(mint_status: 403, retries: 3)
    path = File.join(@dir, 'bogon_ip_v1.csv.gz')

    error = assert_raises(InternetData::Error) { downloader.database.download('bogon_ip_v1', 'csvgz', path) }

    assert_equal :forbidden, error.kind
    assert_equal 403, error.status
    refute error.retryable?
    assert_equal 'NOT_LICENSED', error.rc
    assert_equal ['/api/v2/database/download'], @origin.paths
    refute_path_exists "#{path}.part", 'a refusal left a partial file behind'
  end

  def test_download_bytes_refuses_an_unlicensed_database_the_same_way
    downloader = origin_client(mint_status: 403, retries: 3)

    error = assert_raises(InternetData::Error) { downloader.database.download_bytes('bogon_ip_v1', 'csvgz') }

    assert_equal :forbidden, error.kind
    assert_equal 'NOT_LICENSED', error.rc
    assert_equal ['/api/v2/database/download'], @origin.paths
  end

  private

  def origin_client(retries: 0, **options)
    @origin = Origin.new(body: BLOB, **options)
    Typhoeus::Config.block_connection = false
    InternetData::Client.new(base_url: @origin.base_url, api_key: API_KEY, retries: retries)
  end

  # VmHWM is the highest resident set the process has ever reached, so a buffer
  # that was allocated and freed still shows. Linux only, which is where CI runs.
  def peak_rss
    File.read('/proc/self/status')[/^VmHWM:\s+(\d+) kB/, 1].to_i * 1024
  rescue Errno::ENOENT
    nil
  end
end
