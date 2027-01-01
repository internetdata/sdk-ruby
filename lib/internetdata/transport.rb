# frozen_string_literal: true

require 'cgi'
require 'json'
require 'uri'

module InternetData
  # The generated wire client, with the three things it gets wrong for this API
  # corrected in one place.
  class Transport < ApiClient
    # A request's `run`, with Ethon's refusal of a forked libcurl raised as this
    # library's own error. The batch's hydra is guarded where it runs.
    module ForkGuard
      def run
        ForkedProcessError.guard { super }
      end
    end
    private_constant :ForkGuard

    # The spec's path templates for the lookups, which the client builds itself:
    # no generated class holds them, since a batch queues its requests on a hydra
    # and the generated methods run each request as they build it. The suite
    # holds each one to spec/openapi.yaml.
    LOOKUP_PATH = '/{ip}'
    MYIP_PATH = '/myip'
    ASN_PATH = '/asn/{asn}'
    DOMAIN_PATH = '/domain/{domain}'
    ENTITLEMENT_PATH = '/api/v1/entitlement'
    BATCH_PATH = '/batch'
    # The lookups' operations spell their bearer scheme `bearerAuth` and the
    # database's `BearerAuth`. Config answers the one bearer this client sends
    # under the database's spelling, so a lookup names that.
    LOOKUP_AUTH = %w[BearerAuth].freeze

    # The longest `timeout` curl holds, in whole seconds: INT_MAX / 1000, about
    # 24.8 days. libcurl refuses a longer one, and any negative, and Ethon ignores
    # the refusal, so the call would run with no bound at all. Not 2**31 - 1 ms:
    # Typhoeus rounds a fraction UP to a whole second, so 2147483.001 reached
    # libcurl as 2147484 and failed every call with a raw Ethon::Errors::SetOption.
    LONGEST_TIMEOUT = 2_147_483

    # The longest body POST /batch reads: a longer one is refused whole, with a 413.
    BATCH_MAX_BYTES = 512 * 1024
    # A batch's body before any entry is in it.
    BATCH_ENVELOPE = '{"ips":[],"user_agents":{}}'
    private_constant :BATCH_MAX_BYTES, :BATCH_ENVELOPE

    # `timeout`, once it is a bound curl can hold: seconds, 0 for none. Refused
    # where it is set, because nothing downstream refuses it: a negative ran with
    # no bound, and NaN, Infinity, a number past curl's ceiling or a string failed
    # every call with an error from Ruby, FFI or Ethon that names none of this.
    # NaN fails both comparisons, and an infinity one of them.
    def self.checked_timeout(timeout)
      return timeout if timeout.is_a?(Numeric) && timeout.real? && timeout >= 0 && timeout <= LONGEST_TIMEOUT

      raise ArgumentError,
            "timeout must be a number of seconds from 0 (no bound) to #{LONGEST_TIMEOUT}, not #{timeout.inspect}"
    end

    # `base_url` parsed, once it is an http or https URL naming a host. Refused
    # where it is set: a URL without a scheme raised a raw NoMethodError.
    def self.checked_base_url(base_url)
      # Ruby's own encoding errors, which name no option, came out of the tests below for these.
      unless readable?(base_url.to_s)
        raise ArgumentError, 'base_url must be an http(s) URL in UTF-8 or another ASCII-compatible encoding'
      end

      uri = URI.parse(base_url.to_s)
      refuse_base_url(base_url) unless uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
      refuse_login_past_host(uri)
      # Taken, it failed every lookup, and a middleware then let every visitor through.
      raise ArgumentError, 'base_url must be an http(s) URL with a port from 1 to 65535' unless uri.port.between?(1, 65_535)

      uri
    rescue URI::InvalidURIError
      refuse_base_url(base_url)
    end

    def self.readable?(text)
      text.encoding.ascii_compatible? && text.valid_encoding?
    end

    # A raw /, ? or # in a password ends the host early: `https://alice:123/456@host` is host `alice`,
    # port 123, and the API key would go there. So no `@` is taken past the host, not even one opening a
    # path segment, since what follows it can be a host of one label. No word of the URL is repeated.
    def self.refuse_login_past_host(uri)
      return unless "#{uri.path}#{uri.query}#{uri.fragment}".include?('@')

      raise ArgumentError, 'base_url must be an http(s) URL with no @ after its host: percent-encode a /, ? or # ' \
                           'in its password, and write an @ in its path as %40'
    end

    # The error is logged, so a URL that may hold a login is not repeated in it,
    # and the parser's own error, which quotes the URL, is not its cause.
    def self.refuse_base_url(base_url)
      given = base_url.to_s.match?(/@|%40/) ? '' : ", not #{base_url.inspect}"
      raise ArgumentError, "base_url must be an http(s) URL#{given}", cause: nil
    end
    private_class_method :refuse_base_url, :refuse_login_past_host, :readable?

    # The base URL's `user:password@` as the Basic credential it stands for, nil for none.
    # @api private
    def self.basic_login(uri)
      parts = [uri.user, uri.password].map { |part| URI.decode_uri_component(part.to_s).b }
      parts.all?(&:empty?) ? nil : "Basic #{[parts.join(':')].pack('m0')}"
    end

    # `text` as the UTF-8 a JSON body holds, each byte that is none of it
    # replaced. A string that names another encoding is converted from it. A
    # binary one, which Rack hands over, is read as UTF-8, and so is one tagged
    # US-ASCII, as a process under `LANG=C` reads a file, or one Ruby has no
    # converter for, UTF-7 say.
    def self.utf8(text)
      text = text.to_s
      unless [Encoding::UTF_8, Encoding::BINARY, Encoding::US_ASCII].include?(text.encoding)
        begin
          return text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
        rescue Encoding::ConverterNotFoundError
          # Read as UTF-8 below.
        end
      end

      text = text.dup.force_encoding(Encoding::UTF_8)
      text.valid_encoding? ? text : text.scrub
    end

    # `value` as text a request can carry: a UTF-16 one is sent as its UTF-8
    # text, and raised Encoding::CompatibilityError as it was.
    def self.sendable(value)
      text = value.to_s
      text.encoding.ascii_compatible? ? text : utf8(text)
    end

    # `api_key` without the blanks around it, nil for blanks alone. A control
    # character is refused where it is set, and the key is left out of the
    # message: a CR or LF failed every call with Ethon's raw InvalidValue, whose
    # message quoted the key, and a tab, NUL or DEL went out inside it (2.8.5).
    def self.checked_key(api_key)
      return nil if api_key.nil?
      # `strip` and the match below raised Ruby's own encoding errors for these.
      unless readable?(api_key.to_s)
        raise ArgumentError, 'api_key must be text in UTF-8 or another ASCII-compatible encoding'
      end

      key = api_key.to_s.strip
      raise ArgumentError, 'api_key must not contain a control character' if key.match?(/[[:cntrl:]]/)

      key.empty? ? nil : key
    end

    # The generated Configuration applies a security scheme whatever it holds, so
    # a keyless client would send `Authorization: Bearer ` - an empty credential,
    # which nobody gave, though the API reads it as none.
    # That is also exactly what an unset `${{ secrets.X }}` interpolates to.

    class Config < Configuration
      # The base URL's login as an `Authorization` value, nil for none.
      # @api private
      attr_reader :login

      # Without the key, which the default one printed with every other member.
      def inspect
        "#<#{self.class.name} base_url=#{base_url.inspect}>"
      end

      # Active Support walks a client's instance variables for JSON, bypassing
      # inspect. Only the base URL is safe to show.
      # @api private
      def as_json(_options = nil)
        { 'base_url' => base_url }
      end

      def initialize(api_key: nil, base_url: DEFAULT_BASE_URL, timeout: DEFAULT_TIMEOUT)
        super()
        uri = Transport.checked_base_url(base_url.nil? ? DEFAULT_BASE_URL : base_url)
        self.scheme = uri.scheme
        self.host = uri.port == uri.default_port ? uri.host : "#{uri.host}:#{uri.port}"
        self.base_path = uri.path
        # Every request goes to this base URL. The spec gives each lookup path a
        # server of its own, production's, which an operation the generator
        # emitted would otherwise be sent to whatever base URL the client has.
        self.ignore_operation_servers = true
        self.access_token = Transport.checked_key(api_key)
        @login = Transport.basic_login(uri)
        # nil is unset, as it is on every call: the default, never no bound. 0 is curl's no bound.
        self.timeout = timeout.nil? ? DEFAULT_TIMEOUT : Transport.checked_timeout(timeout)
      end

      # ONLY the bearer scheme, never `super`.
      #
      # The generated settings list every scheme the spec declares - including
      # `?apikey=`, which is there for curl users - and Ruby's client applies
      # ALL of them, so `super` put an empty `?apikey=` in every database call's
      # URL, and `Bearer ` with nothing behind it on a keyless call.
      #
      # A key of blanks alone is no key: unstripped, `'   '` or a tab went out
      # as `Authorization: Bearer` and the blank (2.6.0, measured 2026-10-09).
      #
      # Without a key the base URL's login goes in its place, under the same name,
      # since that is the one the requests ask for. One header holds one of them.
      def auth_settings
        token = access_token.to_s.strip
        value = token.empty? ? login : "Bearer #{token}"
        return {} if value.nil?

        {
          'BearerAuth' => {
            type: 'bearer', in: 'header', key: 'Authorization',
            value: value
          }
        }
      end
    end

    def initialize(config = Config.new)
      super
      @default_headers['User-Agent'] = "internetdata-ruby/#{VERSION}"
    end

    # The base URL alone. A client, its `database` and `oauth` and the middleware
    # core each hold one of these, and printing any of them printed the API key.
    def inspect
      "#<#{self.class.name} base_url=#{@config.base_url.inspect}>"
    end

    # Keep request headers out of JSON too.
    # @api private
    def as_json(_options = nil)
      { 'base_url' => @config.base_url }
    end

    # `follow_location = opts[:follow_location] || true` in the generated client
    # is true for every value it can be given, so the download's 302 would be
    # chased and a multi-gigabyte database read into memory. Nothing this API
    # serves is meant to be followed.
    #
    # `opts[:timeout]` is a per-call override of the configured bound, which the
    # generated client would otherwise apply to every request it builds. It
    # reaches here as an ordinary generated `opts` entry, so one seam bounds
    # every call whether the request was built by hand or by the generator.
    def build_request(http_method, path, opts = {})
      request = super
      request.options[:followlocation] = false
      request.options[:timeout] = Transport.checked_timeout(opts[:timeout]) unless opts[:timeout].nil?
      request.extend(ForkGuard)
    end

    # A request built with `oauth: true` goes to the authorization server, the
    # rest to the API.
    def build_request_url(path, opts = {})
      opts[:oauth] ? "#{oauth_base_url}#{path}" : super
    end

    # Where the authorization server answers: the apex the API host is named
    # under, since the issuer is the apex and the API host serves no OAuth
    # route. `api.` is dropped and `api-<env>.` becomes `<env>.`, so
    # `https://api.internetdata.io` signs in at `https://internetdata.io`; any
    # other base URL is used as given.
    def oauth_base_url
      @config.base_url.sub(%r{\A(https?://)api(?:-([^./:]+))?\.}i) do
        env = Regexp.last_match(2)
        "#{Regexp.last_match(1)}#{env ? "#{env}." : ''}"
      end
    end

    # A 2xx the generated client cannot read as the answer it promises is the
    # server's fault, and a retryable :server_error, as it is on the OAuth calls:
    # a proxy's HTML page, a cut-off or empty body, or an object missing a member
    # the spec requires. The generated reader raised a RuntimeError, a
    # JSON::ParserError or an ArgumentError for those, none of them retried, and
    # handed an empty or non-object body back as nil, as if it were the answer.
    #
    # Every member present is checked against the type the spec gives it before
    # the answer is handed back: the generated reader converts with `to_i` and
    # `to_s`, so `"version":"x"` came back as version 0 and `"version":"3"` as 3,
    # as if either were the answer (2.6.3, measured 2026-10-16).
    def deserialize(response, return_type)
      data = super
      raise Error.new(:server_error, "the API answered with no #{return_type}", status: response.code) if data.nil?

      Transport.check_type!(JSON.parse(response.body.to_s), return_type.to_s, 'the answer') if return_type
      data
    rescue Error
      raise
    rescue StandardError => e
      raise Error.new(:server_error, "could not read the answer as #{return_type}: #{e.message}",
                      status: response.code)
    end

    # A GET for the presigned link the download endpoint hands out.
    #
    # Built here rather than through {#build_request} so it carries NO
    # credential: the presigned URL authorizes itself, and forwarding the API key
    # would hand it to a host with no business holding it. Redirects ARE followed,
    # unlike every other request this client makes, because this one IS the far
    # side of one; the guard exists to stop the API's own 302 pulling a database
    # into memory, not to stop object storage from moving a bucket.
    #
    # The whole-request timeout is dropped and only the connect phase is bounded.
    # Thirty seconds is a sane ceiling on a catalog read and the wrong one on
    # several gigabytes.
    def storage_request(url)
      options = {
        method: :get,
        headers: { 'User-Agent' => @default_headers['User-Agent'] },
        followlocation: true,
        maxredirs: 5,
        connecttimeout: @config.timeout,
        ssl_verifypeer: @config.verify_ssl,
        ssl_verifyhost: @config.verify_ssl_host ? 2 : 0,
      }
      options[:cainfo] = @config.ssl_ca_cert if @config.ssl_ca_cert
      Typhoeus::Request.new(url, options).extend(ForkGuard)
    end

    # A request to the authorization server, which carries no API key: these
    # endpoints have no use for it, and on the token endpoint an `Authorization`
    # header reads as client authentication, which a public client does not have.
    # The one exception is the base URL's login, where sign-in goes to the base
    # URL itself, as through a gateway: never to a host derived from it.
    #
    # The form is encoded here rather than by curl, so a `+` in a value leaves as
    # `%2B` and never arrives as a space.
    def oauth_request(http_method, path, form: nil, json: nil, timeout: nil)
      headers = { 'Accept' => 'application/json' }
      headers['Content-Type'] = 'application/x-www-form-urlencoded' unless form.nil?
      headers['Content-Type'] = 'application/json' unless json.nil?
      headers['Authorization'] = @config.login if @config.login && oauth_base_url == @config.base_url
      request = build_request(http_method, path, header_params: headers, auth_names: [], timeout: timeout,
                                                 oauth: true)
      request.options[:body] = URI.encode_www_form(form) unless form.nil?
      request.options[:body] = JSON.generate(json) unless json.nil?
      request
    end

    # `user_agent` goes as the query parameter only when there is one: nil or
    # empty is none. Built here rather than by a generated client, whose
    # `maxLength` check refuses an agent past the spec's 1024 characters that the
    # API itself cuts there and answers.
    def lookup_request(ip, timeout: nil, user_agent: nil)
      lookup_get(LOOKUP_PATH.sub('{ip}', CGI.escape(ip.to_s)), timeout, user_agent: user_agent)
    end

    def myip_request(timeout: nil, user_agent: nil)
      lookup_get(MYIP_PATH, timeout, user_agent: user_agent)
    end

    def asn_request(asn, timeout: nil)
      lookup_get(ASN_PATH.sub('{asn}', CGI.escape(Transport.sendable(asn))), timeout)
    end

    def domain_request(domain, timeout: nil)
      lookup_get(DOMAIN_PATH.sub('{domain}', CGI.escape(Transport.sendable(domain))), timeout)
    end

    def entitlement_request(timeout: nil)
      lookup_get(ENTITLEMENT_PATH, timeout)
    end

    # The one request with a body: the batch. `user_agents`, keyed by each
    # address as it is in `ips`, is sent only when it holds an entry, never as
    # `{}`: the spec types it an object, never null or empty.
    def batch_request(ips, timeout: nil, user_agents: nil)
      body = { ips: ips.map { |ip| Transport.utf8(ip) } }
      # An agent holding a byte that is no UTF-8 would raise out of the whole batch.
      unless user_agents.nil? || user_agents.empty?
        body[:user_agents] = user_agents.to_h { |ip, agent| [Transport.utf8(ip), Transport.utf8(agent)] }
      end
      build_request(
        :POST, BATCH_PATH,
        header_params: { 'Accept' => 'application/json', 'Content-Type' => 'application/json' },
        # Written here, as batch_chunks measures it: ActiveSupport's `to_json` escapes more.
        body: JSON.generate(body),
        auth_names: LOOKUP_AUTH,
        timeout: timeout,
      )
    end

    # The addresses of each request a batch is sent in: at most BATCH_MAX of them and a body the API
    # reads, so an over-long line never fails the others. One too long on its own is sent alone, and the
    # API's 413 is its error. Measured entry by entry, since a whole batch of long lines is enormous.
    def self.batch_chunks(ips, agents)
      chunks = []
      chunk = []
      bytes = BATCH_ENVELOPE.bytesize
      ips.each do |ip|
        # Its text and a comma in `ips`, and the text again beside its agent in `user_agents`.
        text = json_bytes(ip)
        entry = text + 1
        entry += text + json_bytes(agents[ip]) + 2 if agents.key?(ip)
        if chunk.length == BATCH_MAX || (!chunk.empty? && bytes + entry > BATCH_MAX_BYTES)
          chunks << chunk
          chunk = []
          bytes = BATCH_ENVELOPE.bytesize
        end
        chunk << ip
        bytes += entry
      end
      chunks << chunk unless chunk.empty?
      chunks
    end

    # The bytes a string takes in a body, escaping counted. One longer than any body is not serialized.
    def self.json_bytes(value)
      text = utf8(value)
      text.bytesize > BATCH_MAX_BYTES ? text.bytesize : JSON.generate(text).bytesize
    end
    private_class_method :json_bytes

    # The agent a call sends: nil for none, which an empty one is, as the API
    # reads `user_agent=`. Anything but a String or nil is refused, since its
    # text would be sent as the agent. One past the spec's 1024 characters is
    # sent as it is: the API cuts it there and answers.
    def self.checked_user_agent(user_agent)
      return nil if user_agent.nil?
      raise ArgumentError, "user_agent must be a String, not #{user_agent.inspect}" unless user_agent.is_a?(String)

      # As a batch sends it: an ISO-8859-1 or binary one went out as its raw bytes.
      text = utf8(user_agent)
      text.empty? ? nil : text
    end

    def self.entitlement_result(response)
      body = answer(response)
      begin
        check_type!(body, 'Entitlement', 'the answer')
        Entitlement.build_from_hash(body)
      rescue StandardError => e
        raise Error.new(:server_error, "could not read the answer as Entitlement: #{e.message}",
                        status: response.code)
      end
    end

    def self.lookup_result(response)
      Result.new(checked_answer(response, 'LookupResponse'))
    end

    def self.asn_result(response)
      AsnResult.new(checked_answer(response, 'AsnLookupResponse'))
    end

    def self.domain_result(response)
      DomainResult.new(checked_answer(response, 'DomainLookupResponse'))
    end

    # Whether a parsed value is the generated `type`: a batch entry that is not
    # is that address's error alone.
    def self.conforms?(value, type)
      check_type!(value, type, 'the entry', lookup: true)
    rescue TypeError
      false
    end

    # The two maps of a batch answer, each present even when empty. An answer
    # carrying neither, or one that is no object, is unreadable as a whole, and
    # is retried as one.
    def self.batch_body(response)
      body = answer(response)
      maps = %w[results errors].select { |name| body.key?(name) }
      unless !maps.empty? && maps.all? { |name| body[name].is_a?(Hash) }
        raise Error.new(:server_error, 'the batch answer carried no results and errors object',
                        status: response.code)
      end

      { 'results' => body.fetch('results', {}), 'errors' => body.fetch('errors', {}) }
    end

    # The JSON object a 2xx lookup answer carries; anything else raises the
    # error its status or its unreadable body maps to.
    def self.answer(response)
      raise Error.from_transport(response) if transport_failure?(response)
      raise Error.from_status(response.code, response.headers, response.body) unless response.success?

      parse_object(response)
    end

    # The answer, once every member it carries has the spec's type.
    def self.checked_answer(response, type)
      body = answer(response)
      begin
        check_type!(body, type, 'the answer', lookup: true)
      rescue TypeError => e
        raise Error.new(:server_error, "could not read the answer as #{type}: #{e.message}",
                        status: response.code)
      end
      body
    end

    # The JSON object a 2xx OAuth answer carries. A refusal the authorization
    # server words as an RFC 6749 error raises that; anything else that is not a
    # 2xx raises the ordinary error its status maps to.
    def self.oauth_object(response)
      oauth_success!(response)
      parse_object(response)
    end

    def self.oauth_success!(response)
      raise Error.from_transport(response) if transport_failure?(response)
      return if response.success?

      raise oauth_refusal(response) || Error.from_status(response.code, response.headers, response.body)
    end

    # Only a 4xx whose body is a JSON object with a STRING `error` is the
    # authorization server's own refusal. A 5xx is an outage whatever its body
    # says, and a gateway's page names no OAuth code at all.
    def self.oauth_refusal(response)
      return nil unless (400..499).cover?(response.code)

      body = JSON.parse(response.body.to_s)
      return nil unless body.is_a?(Hash) && body['error'].is_a?(String)

      description = body['error_description'].is_a?(String) ? body['error_description'] : nil
      OauthRequestError.for_code(body['error'], description, status: response.code, headers: response.headers)
    rescue JSON::ParserError
      nil
    end

    def self.transport_failure?(response)
      response.timed_out? || response.code.to_i.zero?
    end

    def self.parse_object(response)
      body = JSON.parse(response.body.to_s)
      return body if body.is_a?(Hash)

      raise Error.new(:server_error, 'the API answered with something other than an object',
                      status: response.code)
    rescue JSON::ParserError => e
      raise Error.new(:server_error, "could not parse the response body: #{e.message}",
                      status: response.code)
    end

    private_class_method :transport_failure?, :parse_object, :oauth_refusal, :answer, :checked_answer

    # The members the spec requires of each answer a lookup, a batch, the
    # entitlement or a database call reads. Each must be there, and not null
    # unless the spec marks it nullable: the generated reader skips the writer of a list or map
    # member that is not one, so `"versions": null` came back as a family with no
    # versions (2.8.1, measured 2026-10-19). A member the spec does not require is
    # one a plan may leave out, every member of a detail object among them, which
    # is `{}` under a false flag. test/database_test.rb holds this to
    # spec/openapi.yaml.
    REQUIRED = {
      'LookupResponse' => %i[ip is_bogon is_tor is_relay is_anycast tor relay location asn hostname],
      'ClassDetail' => [],
      'ProxyDetail' => [],
      'IspproxyDetail' => [],
      'PubproxyDetail' => [],
      'CarrierDetail' => [],
      'SatelliteDetail' => [],
      'SshDetail' => [],
      'SmtpDetail' => [],
      'WebDetail' => %i[port tls_ok session_ok status_code server location title cert_subject_cn
                        cert_subject_o cert_issuer_dn cert_browser_trusted tls_version first_seen last_seen],
      'DnsResolverDetail' => [],
      'BitTorrentDetail' => [],
      'BotDetail' => [],
      'PlaceDetail' => [],
      'UserAgentVerdict' => %i[agent kind verdict],
      'Location' => %i[continent continent_name country country_name timezone currency_code currency_name
                       currency_symbol flag_emoji flag_unicode],
      'Asn' => %i[asn name domain prefix country rpki_status],
      'Company' => %i[name domain],
      'AbuseContact' => %i[email],
      'Whois' => %i[id name org country status source domain abuse_email asn],
      'Rwhois' => %i[id name country source domain abuse_email],
      'ReverseIp' => %i[total],
      'HostedDomains' => %i[total],
      'AsnLookupResponse' => %i[asn name country registry allocated domain],
      'AsnPrefix' => %i[prefix peer_count rpki_status first_seen country size other_origins],
      'ReverseAsn' => %i[total],
      'AsnHostedDomains' => %i[total],
      'DomainLookupResponse' => %i[domain is_registered has_a has_aaaa has_mx has_ns has_cname],
      'DomainDns' => %i[a aaaa mx ns cname],
      'DnsAddressRecord' => %i[ip last_seen],
      'DnsMxRecord' => %i[priority host last_seen],
      'DnsNsRecord' => %i[host last_seen],
      'DnsCnameRecord' => %i[target last_seen],
      'DomainIpRanges' => %i[domain redirects_to total ipv4 ranges],
      'DomainIpRangesDomain' => %i[domain total ipv4],
      'DomainIpRange' => %i[range name country],
      'DisposableDetail' => [],
      'DomainHost' => %i[ip asn],
      'DomainReverseIp' => %i[ip total domains],
      'CohostedDomains' => %i[ip total domains],
      'DomainReverseNs' => %i[total domains],
      'DomainReverseMx' => %i[total domains],
      'DomainCompany' => %i[name domain type country],
      'DomainWeb' => %i[url title description last_seen links],
      'DomainWebLinks' => %i[total hosts],
      'DomainRedirects' => %i[total domains],
      'DomainBacklinks' => %i[total domains],
      'BatchLookupError' => %i[status error],
      'Entitlement' => %i[org_id apikey plan usage],
      'EntitlementApikey' => %i[id expires allowed_cidrs],
      'EntitlementPlan' => %i[key name tier],
      'EntitlementUsage' => %i[requests quota hard_limit window_start window_end],
      'DatabaseList' => %i[databases],
      'Database' => %i[base name summary standing open license_type starts expires renews_at notice_due_at versions],
      'DatabaseVersion' => %i[id version summary formats],
      'DatabaseMetadata' => %i[id updated entries schema size],
      'DatabaseMetadataColumn' => %i[name type],
      'DatabaseChecksumsResponse' => %i[id format checksums],
      'DbChecksums' => %i[md5 sha1 sha256 sha512],
      'DownloadList' => %i[downloads],
      'Download' => %i[dataset_id format outcome sample open bytes http_status apikey_id client_ip user_agent created],
    }.freeze

    # RFC 3339's full-date, the spec's `date`, and its date-time, the spec's
    # `date-time`, its `T` and `Z` in either case, as RFC 3339 allows: through
    # 2.8.4 a lowercase one failed the call. Anything else reached the
    # generated reader's Date.parse or Time.parse, which read "monday" as this
    # week's, "10:00" as today in the process's zone and 30 February as 2 March
    # (2.8.2, measured 2026-10-20).
    RFC3339_DATE = /\A(\d{4})-(\d{2})-(\d{2})\z/
    RFC3339_DATE_TIME = /\A(\d{4})-(\d{2})-(\d{2})[Tt](\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(?:[Zz]|[+-](\d{2}):(\d{2}))\z/

    # A date in the form its type names, on a day and at a time that exist: an
    # hour of 24 rolls over the way a missing day does.
    def self.date?(value, type)
      m = (type == 'Date' ? RFC3339_DATE : RFC3339_DATE_TIME).match(value)
      return false unless m && Date.valid_date?(m[1].to_i, m[2].to_i, m[3].to_i)

      type == 'Date' || (m[4].to_i < 24 && m[5].to_i < 60 && m[6].to_i < 60 && m[7].to_i < 24 && m[8].to_i < 60)
    end

    # True when the parsed `value` has the generated `type`, a model's members
    # recursively; raises TypeError naming where it does not. No list entry or
    # map value the spec describes may be null: through 2.8.1 one came back as
    # nil, or as 0 in `size`.
    #
    # In a lookup's answer (`lookup:`) no member at any depth may be null either,
    # but one the spec marks nullable, a place's two coordinates: a plan leaves a
    # member out and never sends it null, so a null is no answer, and `included?`
    # would say the plan has it.
    def self.check_type!(value, type, where, lookup: false)
      raise TypeError, "#{where} is null" if value.nil?

      typed =
        case type
        when 'String' then value.is_a?(String)
        when 'Date', 'Time' then value.is_a?(String) && date?(value, type)
        when 'Integer' then value.is_a?(Integer)
        when 'Float' then value.is_a?(Numeric)
        when 'Boolean' then [true, false].include?(value)
        # The spec's `type: object`, a sample row: through 2.8.5 a row of 1, "x"
        # or [] came back as the answer.
        when 'Object' then value.is_a?(Hash)
        when /\AArray<(?<inner>.+)>\z/
          inner = Regexp.last_match(:inner)
          value.is_a?(Array) &&
            value.each_with_index.all? { |v, i| check_type!(v, inner, "#{where}[#{i}]", lookup: lookup) }
        when /\AHash<String, ?(?<inner>.+)>\z/
          inner = Regexp.last_match(:inner)
          value.is_a?(Hash) && value.all? { |k, v| check_type!(v, inner, "#{where}.#{k}", lookup: lookup) }
        else
          model = InternetData.const_get(type)
          if model.respond_to?(:openapi_types)
            value.is_a?(Hash) &&
              model.openapi_types.all? { |attr, member| check_member!(model, attr, member, value, where, lookup) }
          else
            value.is_a?(String) # an enum
          end
        end
      return true if typed

      raise TypeError, "#{where} is not a #{type}"
    end

    # A member absent or null reads as absent, unless the spec requires it, or the
    # answer is a lookup's and carries it null. A nullable one may be null, but a
    # required one must still be there: left out, a key's `expires` read as nil,
    # which says it never expires.
    def self.check_member!(model, attr, member, value, where, lookup)
      key = model.attribute_map[attr].to_s
      return check_type!(value[key], member.to_s, "#{where}.#{key}", lookup: lookup) unless value[key].nil?

      required = REQUIRED.fetch(model.name.split('::').last).include?(attr)
      return true unless required || (lookup && value.key?(key))
      return true if value.key?(key) && model.openapi_nullable.include?(attr)

      raise TypeError, "#{where}.#{key} is #{value.key?(key) ? 'null' : 'missing'}"
    end

    private_class_method :check_member!

    private

    def lookup_get(path, timeout, user_agent: nil)
      build_request(:GET, path, query_params: user_agent ? { user_agent: user_agent } : {},
                                header_params: { 'Accept' => 'application/json' }, auth_names: LOOKUP_AUTH,
                                timeout: timeout)
    end
  end
end
