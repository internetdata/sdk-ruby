# frozen_string_literal: true

module InternetData
  # What every lookup answer shares: the response exactly as it came off the
  # wire, and whether your plan carries a member at all.
  module Answer
    # The response exactly as it came off the wire, with its original names.
    # Frozen, because the cache hands this same object to every later caller of
    # the address.
    attr_reader :raw

    def initialize(raw)
      @raw = deep_freeze(raw)
      freeze
    end

    # Whether your plan includes a member at all, told apart from a member your
    # plan includes that answered false.
    #
    #   result.included?(:is_vpn)   # => false, not in your plan
    #   result.is_vpn               # => nil
    def included?(field)
      @raw.key?(field.to_s)
    end

    def to_h
      @raw
    end

    def ==(other)
      other.is_a?(self.class) && other.raw == @raw
    end
    alias eql? ==

    def hash
      [self.class, @raw].hash
    end

    private

    def deep_freeze(value)
      case value
      when Hash then value.each { |_, v| deep_freeze(v) }.freeze
      when Array then value.each { |v| deep_freeze(v) }.freeze
      else value.freeze
      end
    end
  end

  # What a lookup of an address answers.
  #
  # An **absent** member is one your plan does not include. It never means "we
  # could not check", so `nil` and `false` are genuinely different answers: `nil`
  # is "not in your plan", `false` is "checked, and no".
  #
  # Ruby makes that easy to lose, because `nil` and `false` are both falsy. Read
  # the field itself (`is_vpn`) when the difference matters, ask {#included?}
  # when you need to know whether your plan carries it at all, and use the
  # predicate (`vpn?`) when you only care whether the address is flagged. A
  # predicate always answers `true` or `false`, never `nil`.
  #
  # A detail object that is present but empty (`{}`, or Web IP's `[]`) means the
  # flag above it is false. A populated one always carries every one of its keys.
  # Details and objects are the wire hashes with their original string keys, so
  # `result.vpn['provider']`, and the same holds inside them: a member a plan
  # leaves out of an object, such as `location['city']`, is absent, never empty.
  # An answer without `company` or `abuse` (the free plan carries neither) reads
  # `nil` from both, and `included?` says false.
  class Result
    include Answer

    FLAGS = %w[
      is_vpn is_tor is_relay is_resproxy is_dcproxy is_mobproxy is_ispproxy is_pubproxy is_hosting is_cdn is_bot
      is_place is_anycast is_carrier is_satellite is_ssh is_smtp is_web is_dns_resolver is_bittorrent
    ].freeze

    # The detail object behind each flag that has one; `is_anycast` has none.
    DETAILS = %w[
      vpn tor relay resproxy dcproxy mobproxy ispproxy pubproxy hosting cdn bot place carrier satellite ssh smtp
      dns_resolver bittorrent
    ].freeze

    # The details that are a list of rows rather than one object.
    DETAIL_LISTS = %w[web].freeze

    # The address that was looked up, normalized: `::ffff:a.b.c.d` answers as
    # `a.b.c.d`.
    def ip
      @raw['ip']
    end

    # Whether the address is reserved space, answered from the address alone.
    # Every answer. A bogon never reaches the network: this library answers it.
    def is_bogon
      @raw['is_bogon']
    end

    # `is_bogon` with an absent member read as false.
    def bogon?
      @raw['is_bogon'] == true
    end

    # Whether the address is a VPN service's server (VPN IP), or nil when your
    # plan does not include it. On a paid plan.
    def is_vpn
      @raw['is_vpn']
    end

    # `is_vpn` with an absent member read as false.
    def vpn?
      @raw['is_vpn'] == true
    end

    # Whether the address is a Tor node (Tor IP). Every answer.
    def is_tor
      @raw['is_tor']
    end

    # `is_tor` with an absent member read as false.
    def tor?
      @raw['is_tor'] == true
    end

    # Whether the address is an anonymizing relay such as iCloud Private Relay
    # (Relay IP). Every answer.
    def is_relay
      @raw['is_relay']
    end

    # `is_relay` with an absent member read as false.
    def relay?
      @raw['is_relay'] == true
    end

    # Whether the address is a residential proxy exit in Residential Proxy IP's
    # 90-day window, or nil when your plan does not include it. On a paid plan.
    def is_resproxy
      @raw['is_resproxy']
    end

    # `is_resproxy` with an absent member read as false.
    def resproxy?
      @raw['is_resproxy'] == true
    end

    # Whether the address is in Datacenter Proxy IP's 90-day window, or nil when
    # your plan does not include it. On a paid plan.
    def is_dcproxy
      @raw['is_dcproxy']
    end

    # `is_dcproxy` with an absent member read as false.
    def dcproxy?
      @raw['is_dcproxy'] == true
    end

    # Whether the address is in Mobile Proxy IP's 90-day window, or nil when
    # your plan does not include it. On a paid plan.
    def is_mobproxy
      @raw['is_mobproxy']
    end

    # `is_mobproxy` with an absent member read as false.
    def mobproxy?
      @raw['is_mobproxy'] == true
    end

    # Whether the address is an ISP proxy: a proxy server in a datacenter, on
    # address space an internet service provider registers or announces. Nil when
    # your plan does not include it. On a paid plan.
    def is_ispproxy
      @raw['is_ispproxy']
    end

    # `is_ispproxy` with an absent member read as false.
    def ispproxy?
      @raw['is_ispproxy'] == true
    end

    # Whether the address is in Public Proxy IP's 90-day window (a public proxy
    # listens here, or its traffic left from here), or nil when your plan does not
    # include it. On a paid plan.
    def is_pubproxy
      @raw['is_pubproxy']
    end

    # `is_pubproxy` with an absent member read as false.
    def pubproxy?
      @raw['is_pubproxy'] == true
    end

    # Whether the address is on a hosting or cloud network (Hosting IP), or nil
    # when your plan does not include it. On a paid plan.
    def is_hosting
      @raw['is_hosting']
    end

    # `is_hosting` with an absent member read as false.
    def hosting?
      @raw['is_hosting'] == true
    end

    # Whether the address is on a content delivery network (CDN IP), or nil when
    # your plan does not include it. On a paid plan.
    def is_cdn
      @raw['is_cdn']
    end

    # `is_cdn` with an absent member read as false.
    def cdn?
      @raw['is_cdn'] == true
    end

    # Whether an automated client uses the address (Bot IP): a search engine's
    # or an AI company's crawler, an uptime monitor, an internet scanner or a
    # webhook sender, or nil when your plan does not include it. On a paid plan; `bot` says whose.
    def is_bot
      @raw['is_bot']
    end

    # `is_bot` with an absent member read as false.
    def bot?
      @raw['is_bot'] == true
    end

    # Whether the address sits in a known place, such as an airport or a
    # datacenter campus (IP Place), or nil when your plan does not include it. On
    # a paid plan.
    def is_place
      @raw['is_place']
    end

    # `is_place` with an absent member read as false.
    def place?
      @raw['is_place'] == true
    end

    # Whether the address is announced from many places at once (Anycast IP).
    # Every answer.
    def is_anycast
      @raw['is_anycast']
    end

    # `is_anycast` with an absent member read as false.
    def anycast?
      @raw['is_anycast'] == true
    end

    # Whether the address is in a mobile carrier's address space (Carrier IP),
    # or nil when your plan does not include it. On a paid plan.
    def is_carrier
      @raw['is_carrier']
    end

    # `is_carrier` with an absent member read as false.
    def carrier?
      @raw['is_carrier'] == true
    end

    # Whether the address is in a satellite operator's address space (Satellite
    # IP), or nil when your plan does not include it. On a paid plan.
    def is_satellite
      @raw['is_satellite']
    end

    # `is_satellite` with an absent member read as false.
    def satellite?
      @raw['is_satellite'] == true
    end

    # Whether an SSH server answered on the address (SSH IP), or nil when your
    # plan does not include it. On a paid plan.
    def is_ssh
      @raw['is_ssh']
    end

    # `is_ssh` with an absent member read as false.
    def ssh?
      @raw['is_ssh'] == true
    end

    # Whether a mail server answered on the address (SMTP IP), or nil when your
    # plan does not include it. On a paid plan.
    def is_smtp
      @raw['is_smtp']
    end

    # `is_smtp` with an absent member read as false.
    def smtp?
      @raw['is_smtp'] == true
    end

    # Whether a web server answered on the address on port 80 or 443 (Web IP),
    # or nil when your plan does not include it. On a paid plan.
    def is_web
      @raw['is_web']
    end

    # `is_web` with an absent member read as false.
    def web?
      @raw['is_web'] == true
    end

    # Whether a DNS server answered on the address (DNS Resolver IP), or nil
    # when your plan does not include it. A server may answer only for its own
    # domains. For an open resolver, `recursion_available` and `answer_correct`
    # in `dns_resolver` are both true. On a paid plan.
    def is_dns_resolver
      @raw['is_dns_resolver']
    end

    # `is_dns_resolver` with an absent member read as false.
    def dns_resolver?
      @raw['is_dns_resolver'] == true
    end

    # Whether a BitTorrent client was seen on the address in the last 90 days
    # (BitTorrent IP), or nil when your plan does not include it. On a paid plan.
    def is_bittorrent
      @raw['is_bittorrent']
    end

    # `is_bittorrent` with an absent member read as false.
    def bittorrent?
      @raw['is_bittorrent'] == true
    end

    # VPN IP's row for the address. On a paid plan. Some plans include the
    # provider without its `confidence`.
    def vpn
      @raw['vpn']
    end

    # Tor IP's row. Every answer.
    def tor
      @raw['tor']
    end

    # Relay IP's row. Every answer.
    def relay
      @raw['relay']
    end

    # Detail for `is_resproxy`. On a paid plan that includes it. Its `match`,
    # where served, says how the address matched: `address` (this address itself)
    # or `block` (another address in its IPv6 /64).
    def resproxy
      @raw['resproxy']
    end

    # Detail for `is_dcproxy`. On a paid plan that includes it.
    def dcproxy
      @raw['dcproxy']
    end

    # Detail for `is_mobproxy`, with `match` as {#resproxy} has it. On a paid plan
    # that includes it.
    def mobproxy
      @raw['mobproxy']
    end

    # Detail for `is_ispproxy`: `provider`, `provider_name`, `first_seen`,
    # `last_seen` and `confidence`. On a paid plan that includes it.
    def ispproxy
      @raw['ispproxy']
    end

    # Detail for `is_pubproxy`. On a paid plan that includes it.
    def pubproxy
      @raw['pubproxy']
    end

    # Detail for `is_hosting`. On a paid plan.
    def hosting
      @raw['hosting']
    end

    # Detail for `is_cdn`. On a paid plan.
    def cdn
      @raw['cdn']
    end

    # Detail for `is_bot`: whose bot uses the address (`provider`,
    # `provider_name`), its bots as their user agents name them (`agents`), what
    # they do (`categories`) and whether the operator vouches for the address
    # (`verified`, `identity`, `verified_by`). On a paid plan.
    def bot
      @raw['bot']
    end

    # Detail for `is_place`: the place's `category`, `name`, `brand`, `city`,
    # `region`, `country`, `iata` and `confidence`, and its point, `latitude` and
    # `longitude`, which are nil for a place that moves. `coord_precision` says
    # what the point is of: `place`, the place itself; `address`, its street
    # address; `postal_code` or `city`, the center of either. On a paid plan that
    # includes it.
    def place
      @raw['place']
    end

    # Detail for `is_carrier`. On a paid plan.
    def carrier
      @raw['carrier']
    end

    # Detail for `is_satellite`. On a paid plan.
    def satellite
      @raw['satellite']
    end

    # Detail for `is_ssh`. On a paid plan.
    def ssh
      @raw['ssh']
    end

    # Detail for `is_smtp`. On a paid plan.
    def smtp
      @raw['smtp']
    end

    # Detail for `is_web`: a row per port that answered, lowest first. On a paid plan.
    def web
      @raw['web']
    end

    # Detail for `is_dns_resolver`. On a paid plan.
    def dns_resolver
      @raw['dns_resolver']
    end

    # Detail for `is_bittorrent`. On a paid plan.
    def bittorrent
      @raw['bittorrent']
    end

    # Where the address is, as a wire hash (`result.location['country']`). Every
    # answer; the city and finer members on a paid plan.
    def location
      @raw['location']
    end

    # The network announcing the address, from IP ASN, as a wire hash
    # (`result.asn['name']`), with asn 0 where none does. Every answer; the
    # network's type on a paid plan.
    def asn
      @raw['asn']
    end

    # Who uses the address, from IP Company, as a wire hash, or nil when your
    # plan does not include it. On a paid plan that includes it.
    def company
      @raw['company']
    end

    # The name the address's reverse DNS (PTR) record points to in IP RDNS,
    # empty when it has none. Every answer.
    def hostname
      @raw['hostname']
    end

    # Where to report abuse, from IP Abuse Contact, as a wire hash, or nil when
    # your plan does not include it. On a paid plan that includes it.
    def abuse
      @raw['abuse']
    end

    # IP Whois's most specific record covering the address. On a paid plan that
    # includes it.
    def whois
      @raw['whois']
    end

    # IP RWHOIS's most specific network covering the address. On a paid plan
    # that includes it.
    def rwhois
      @raw['rwhois']
    end

    # How many domains Reverse IP finds on the address, and the 10 most popular,
    # as `{'total' => n, 'domains' => [...]}`: `domains` is `[]` when none does.
    # On a paid plan that includes it.
    def reverse_ip
      @raw['reverse_ip']
    end

    # The same answer as {#reverse_ip}, which replaces it; served beside it
    # until a later major.
    #
    # @deprecated Use {#reverse_ip}.
    def hosted_domains
      @raw['hosted_domains']
    end

    # What the API made of the user agent the lookup sent, as a wire hash
    # (`result.user_agent['verdict']`): agent, the agent it names (`Googlebot`,
    # `Chrome`, `Unknown` where it names none); kind, what kind of client it
    # says it is (`browser`, `bot`, `ai-bot` and the rest); and verdict,
    # `verified` where the agent's operator vouches for this address, `spoofed`
    # where it does not, `unverifiable` for a bot nothing published can confirm,
    # or `not_bot` for a browser, an app or a script. Present only when the
    # lookup sent an agent and the answer comes from a paid plan that includes it;
    # nil on a bogon, which is answered locally.
    def user_agent
      @raw['user_agent']
    end

    # On every answer, false: a key past its organization's quota, or a paid
    # key's overage cap, is refused with a `429` rather than answered, and the
    # member stays for the clients that read it. A true one (none today) is never
    # returned: the call raises `:quota_exceeded` carrying it as {Error#result}.
    def cap_reached
      @raw['cap_reached']
    end

    # `cap_reached` with an absent member read as false.
    def cap_reached?
      @raw['cap_reached'] == true
    end

    def inspect
      "#<#{self.class} ip=#{ip.inspect} is_bogon=#{is_bogon.inspect} is_vpn=#{is_vpn.inspect}>"
    end
  end
end
