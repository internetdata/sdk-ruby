# frozen_string_literal: true

module InternetData
  # The licensed database downloads, reached as `client.database`.
  #
  # Not to be confused with {Database}, which is one entry in a {#list}, nor with
  # the generated {DatabaseV2Api} underneath, which speaks the wire.
  #
  # Every JSON call here takes `timeout:`, in seconds, bounding each ATTEMPT of
  # that call alone and overriding the bound the client was built with; one the
  # client would refuse raises ArgumentError before any request. The two
  # transfers take none, and are refused it rather than ignoring it: a database
  # runs to gigabytes and minutes, so a bound that suits a JSON call would
  # abandon a healthy download.
  #
  # A dataset ID, format or build in a wide encoding is sent as its UTF-8 text,
  # and one that is no valid text raises `:bad_request` before any request.
  class DatabaseApi
    # An http(s) URL that names its host: what a caller can fetch as it is.
    # The login is taken possessively, so one with nothing after it is never read as the host.
    WHOLE_URL = %r{\Ahttps?://(?:[^/?#]*@)?+[^/?#:@\x00-\x20\x7f]}i
    private_constant :WHOLE_URL

    def initialize(transport, retries:)
      @transport = transport
      @api = DatabaseV2Api.new(transport)
      @retries = retries
    end

    # The database FAMILIES your organization may see, with its license beside
    # each one.
    #
    # A license is held against the family while a download names one version, so
    # the IDs {#download}, {#download_bytes}, {#download_url}, {#checksums} and
    # {#metadata} take come from each family's `versions`, not from the family.
    #
    # This is the server's answer for this key, so a listing held from one key is
    # not an answer for another.
    #
    # @param timeout [Numeric, nil] seconds this attempt may take, for THIS call only.
    def list(timeout: nil)
      call { @api.list_databases(timeout: timeout).databases }
    end

    # What is inside one database: schema, sample rows, row count and sizes.
    #
    # `updated` and `entries` answer whether today's build is worth fetching, and
    # `size` is bytes per format, which is what a transfer should be budgeted
    # against before it starts.
    #
    # @param timeout [Numeric, nil] seconds this attempt may take, for THIS call only.
    def metadata(id, timeout: nil)
      id = sendable(id, 'the dataset ID')
      call { @api.database_metadata_v2(id, timeout: timeout) }
    end

    # The digests for one published file.
    #
    # Returns the whole set rather than one algorithm: which digests a database
    # publishes is the API's choice, not ours, and the response nests them one
    # level down under `checksums`.
    #
    # @param timeout [Numeric, nil] seconds this attempt may take, for THIS call only.
    def checksums(id, format, timeout: nil)
      id = sendable(id, 'the dataset ID')
      format = sendable(format, 'the format')
      check_format!(format)
      call { @api.database_checksum_v2(id, format, timeout: timeout).checksums }
    end

    # Your organization's recent download attempts, newest first, refusals
    # included.
    #
    # @param timeout [Numeric, nil] seconds this attempt may take, for THIS call only.
    def downloads(limit: nil, timeout: nil)
      call { @api.list_downloads(limit: limit, timeout: timeout).downloads }
    end

    # The time-limited URL for one database file.
    #
    # Presigned, so it carries no credential of yours and can be handed to
    # anything that speaks HTTP. The URL is returned rather than the bytes so the
    # caller decides how to transfer a file that routinely runs to gigabytes. The
    # link only has to be valid when a transfer starts, so one already running
    # isn't cut off when it lapses.
    #
    # @param build [String, nil] one build of the database, as a
    #   `database.updated` webhook names it (`20261105.0t53s5`), so the file is
    #   the one whose `sha256` the webhook carries. nil or empty, the default, is
    #   the build that is live. A build is kept 7 days; past that the call raises
    #   `bad_request` with the message `BUILD_GONE`.
    # @param timeout [Numeric, nil] seconds this attempt may take, for THIS call
    #   only. It bounds the request that MINTS the link, which is an ordinary
    #   JSON call, and says nothing about the transfer you then run with it.
    def download_url(id, format, build: nil, timeout: nil)
      id = sendable(id, 'the dataset ID')
      format = sendable(format, 'the format')
      check_format!(format)
      build = checked_build(build)
      call { redirect_location(id, format, build, timeout) }
    end

    # Download one database file to `path`, and return the bytes written.
    #
    # The bytes land in a neighboring `.part` file that is renamed on completion,
    # so a transfer that dies half way leaves no truncated file that reads as a
    # whole database, and a refresh that fails does not destroy the copy already
    # there. Nothing beyond one chunk is ever held in memory, whatever the
    # database weighs.
    #
    # @param build [String, nil] one build of the database, as `download_url`
    #   takes it.
    def download(id, format, path, build: nil)
      partial = "#{path}.part"
      begin
        url = download_url(id, format, build: build)
        written = File.open(partial, 'wb') { |file| transfer(url) { |chunk| file.write(chunk) } }
        File.rename(partial, path)
      rescue StandardError
        File.delete(partial) if File.exist?(partial)
        raise
      end
      written
    end

    # Download one database file and hand back its bytes.
    #
    # **This holds the entire file in memory**, and the catalog spans seven orders
    # of magnitude: `bogon_asn_v1` is a few hundred bytes while the largest
    # published database is over 5 GiB. Reach for it at the small end, where the
    # bytes go straight into a parser, and use {#download} for anything you have
    # not measured with {#metadata}.
    #
    # @param build [String, nil] one build of the database, as `download_url`
    #   takes it.
    def download_bytes(id, format, build: nil)
      url = download_url(id, format, build: build)
      bytes = String.new(encoding: Encoding::BINARY)
      transfer(url) { |chunk| bytes << chunk }
      bytes
    end

    private

    # The transfer of a presigned link, retried only while nothing has reached the
    # block: object storage failing before the body is as transient as any
    # outage, while a body that dies part way is not fetched again, because the
    # bytes already handed over cannot be taken back.
    def transfer(url, &sink)
      delivered = false
      Retries.with_retries(@retries, retry_if: -> { !delivered }) do
        stream(url) do |chunk|
          delivered = true
          sink.call(chunk)
        end
      end
    end

    # Runs one transfer of a presigned link, handing each chunk to the block, and
    # returns the bytes that reached it.
    #
    # Typhoeus only streams when a request carries an `on_body` callback: with
    # one set, Ethon's write callback passes the chunk on INSTEAD of appending it
    # to `response.body`, so the ceiling on a transfer of any size is one chunk.
    # The callback must therefore never answer `:unyielded`, which is the value
    # that means "nobody took this" and puts the chunk back in the buffer.
    def stream(url)
      written = 0
      served = nil
      request = @transport.storage_request(url)
      request.on_headers { |response| served = response.code }
      request.on_body do |chunk, _response|
        # An error page has no bounded size, so a refusal is aborted here rather
        # than read and then classified.
        next :abort unless served == 200

        yield chunk
        written += chunk.bytesize
      end

      settle(request.run, written)
    end

    def settle(response, written)
      status = response.code.to_i
      # No status at all means the transfer never reached HTTP: DNS, connect,
      # TLS or a timeout, and curl's own reason is the only thing that says
      # which. It is also what a :partial_file arrives as once a status IS in
      # hand, which is where a transfer that died mid-flight fails rather than
      # leaving a short file that reads as a whole database. The declared-length
      # check other bindings hand-roll is curl's job here.
      #
      # A redirect curl could not follow (nothing listening, no such host, a loop)
      # keeps its 3xx as the status. :write_error is our own abort of a body, on a
      # 3xx with nothing to follow, which is storage's answer.
      unfollowed = status.between?(300, 399) && !%i[ok write_error].include?(response.return_code)
      raise Error.from_transport(response) if status.zero? || unfollowed

      unless status == 200
        raise Error.from_status(status, response.headers, nil,
                                message: "object storage refused the download link with status #{status}")
      end
      raise Error.from_transport(response) unless response.success?

      written
    end

    # The 302 is this operation's SUCCESS case, but the generated client treats
    # every non-2xx as a failure, so it arrives as an ApiError carrying the
    # Location header.
    # A format the API does not publish is refused HERE rather than sent.
    #
    # The generator used to emit this check inline in the wire client; naming
    # the enum in the spec made it stop, so an unknown format became a network
    # round trip and a 400. Owning it in this layer keeps the behaviour where a
    # caller can see it and independent of what the generator feels like
    # emitting.
    def check_format!(format)
      return if DatabaseFormat.all_vars.include?(format)

      raise ArgumentError,
            "invalid value for \"format\", must be one of #{DatabaseFormat.all_vars}"
    end

    # nil for an empty name, so a value read from an unset setting downloads the
    # live build.
    def checked_build(build)
      return nil if build.nil?
      raise ArgumentError, "build must be a String, not #{build.inspect}" unless build.is_a?(String)

      text = sendable(build, 'the build')
      text.empty? ? nil : text
    end

    # A String as text a request can carry, and anything else as given. The
    # generated client's pattern test raised Encoding::CompatibilityError for a
    # UTF-16 one, and ArgumentError for a byte that is no text.
    def sendable(value, name)
      return value unless value.is_a?(String)
      raise Error.new(:bad_request, "#{name} is not valid text") unless value.valid_encoding?

      Transport.sendable(value)
    end

    # No error from here has a cause: an ApiError's message holds the answer's
    # headers, and so the signed link, which a logger would print with it.
    def redirect_location(id, format, build, timeout)
      _, status, = @api.download_database_v2_with_http_info(id, format, build: build, timeout: timeout)
      raise Error.new(:server_error, 'expected a redirect to object storage', status: status)
    rescue ApiError => e
      raise error_for(e), cause: nil unless e.code == 302

      location = e.response_headers && e.response_headers['Location']
      location = location.last if location.is_a?(Array)
      # Read as bytes, since a header need not be valid text.
      return location if location.to_s.b.match?(WHOLE_URL)

      # The link is signed, so it is left out of the message.
      missing = location.to_s.b.strip.empty?
      message = missing ? 'the redirect carried no Location header' : 'the redirect led to no whole http(s) URL'
      raise Error.new(:server_error, message, status: 302), cause: nil
    end

    def call(&block)
      Retries.with_retries(@retries) do
        block.call
      rescue ApiError => e
        raise error_for(e)
      end
    end

    def error_for(api_error)
      return Error.new(:network, api_error.message) if api_error.code.to_i.zero?

      Error.from_status(api_error.code, api_error.response_headers, api_error.response_body)
    end
  end
end
