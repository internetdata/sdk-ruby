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
  # An answer without `company` or `abuse` (the basics carry neither) reads `nil`
  # from both, and `included?` says false.
  class Result
    include Answer

    FLAGS = %w[
      is_vpn is_tor is_relay is_resproxy is_dcproxy is_mobproxy is_pubproxy is_hosting is_cdn is_bot
      is_anycast is_carrier is_satellite is_ssh is_smtp is_web is_dns_resolver is_bittorrent
    ].freeze

    # The detail object behind each flag that has one; `is_anycast` has none.
    DETAILS = %w[
      vpn tor relay resproxy dcproxy mobproxy pubproxy hosting cdn bot carrier satellite ssh smtp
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
    # plan does not include it. Paid plans and a free key's full answers.
    def is_vpn
      @raw['is_vpn']
    end

    # `is_vpn` with an absent member read as false.
    def vpn?
      @raw['is_vpn'] == true
    end

    # Whether the address is a Tor exit (Tor IP). Every answer.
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
    # 90-day window, or nil when your plan does not include it. Paid plans and a
    # free key's full answers.
    def is_resproxy
      @raw['is_resproxy']
    end

    # `is_resproxy` with an absent member read as false.
    def resproxy?
      @raw['is_resproxy'] == true
    end

    # Whether the address is in Datacenter Proxy IP's 90-day window, or nil when
    # your plan does not include it. Paid plans and a free key's full answers.
    def is_dcproxy
      @raw['is_dcproxy']
    end

    # `is_dcproxy` with an absent member read as false.
    def dcproxy?
      @raw['is_dcproxy'] == true
    end

    # Whether the address is in Mobile Proxy IP's 90-day window, or nil when
    # your plan does not include it. Paid plans and a free key's full answers.
    def is_mobproxy
      @raw['is_mobproxy']
    end

    # `is_mobproxy` with an absent member read as false.
    def mobproxy?
      @raw['is_mobproxy'] == true
    end

    # Whether a public proxy listens on the address or its traffic left from it
    # (Public Proxy IP), or nil when your plan does not include it. Paid plans
    # and a free key's full answers.
    def is_pubproxy
      @raw['is_pubproxy']
    end

    # `is_pubproxy` with an absent member read as false.
    def pubproxy?
      @raw['is_pubproxy'] == true
    end

    # Whether the address is on a hosting or cloud network (Hosting IP), or nil
    # when your plan does not include it. Paid plans and a free key's full
    # answers.
    def is_hosting
      @raw['is_hosting']
    end

    # `is_hosting` with an absent member read as false.
    def hosting?
      @raw['is_hosting'] == true
    end

    # Whether the address is on a content delivery network (CDN IP), or nil when
    # your plan does not include it. Paid plans and a free key's full answers.
    def is_cdn
      @raw['is_cdn']
    end

    # `is_cdn` with an absent member read as false.
    def cdn?
      @raw['is_cdn'] == true
    end

    # Whether an automated client uses the address (Bot IP): a search engine's
    # or an AI company's crawler, an uptime monitor, an internet scanner or a
    # webhook sender, or nil when your plan does not include it. Paid plans and
    # a free key's full answers; `bot` says whose.
    def is_bot
      @raw['is_bot']
    end

    # `is_bot` with an absent member read as false.
    def bot?
      @raw['is_bot'] == true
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
    # or nil when your plan does not include it. Paid plans and a free key's
    # full answers.
    def is_carrier
      @raw['is_carrier']
    end

    # `is_carrier` with an absent member read as false.
    def carrier?
      @raw['is_carrier'] == true
    end

    # Whether the address is in a satellite operator's address space (Satellite
    # IP), or nil when your plan does not include it. Paid plans and a free
    # key's full answers.
    def is_satellite
      @raw['is_satellite']
    end

    # `is_satellite` with an absent member read as false.
    def satellite?
      @raw['is_satellite'] == true
    end

    # Whether an SSH server answered on the address (SSH IP), or nil when your
    # plan does not include it. Paid plans and a free key's full answers.
    def is_ssh
      @raw['is_ssh']
    end

    # `is_ssh` with an absent member read as false.
    def ssh?
      @raw['is_ssh'] == true
    end

    # Whether a mail server answered on the address (SMTP IP), or nil when your
    # plan does not include it. Paid plans and a free key's full answers.
    def is_smtp
      @raw['is_smtp']
    end

    # `is_smtp` with an absent member read as false.
    def smtp?
      @raw['is_smtp'] == true
    end

    # Whether a web server answered on the address on port 80 or 443 (Web IP),
    # or nil when your plan does not include it. Paid plans and a free key's
    # full answers.
    def is_web
      @raw['is_web']
    end

    # `is_web` with an absent member read as false.
    def web?
      @raw['is_web'] == true
    end

    # Whether an open DNS resolver answered on the address (DNS Resolver IP), or
    # nil when your plan does not include it. Paid plans and a free key's full
    # answers.
    def is_dns_resolver
      @raw['is_dns_resolver']
    end

    # `is_dns_resolver` with an absent member read as false.
    def dns_resolver?
      @raw['is_dns_resolver'] == true
    end

    # Whether a BitTorrent client was seen on the address in the last 90 days
    # (BitTorrent IP), or nil when your plan does not include it. Paid plans and
    # a free key's full answers.
    def is_bittorrent
      @raw['is_bittorrent']
    end

    # `is_bittorrent` with an absent member read as false.
    def bittorrent?
      @raw['is_bittorrent'] == true
    end

    # VPN IP's row for the address. Paid plans and a free key's full answers.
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

    # Detail for `is_resproxy`. Paid plans and a free key's full answers.
    def resproxy
      @raw['resproxy']
    end

    # Detail for `is_dcproxy`. Paid plans and a free key's full answers.
    def dcproxy
      @raw['dcproxy']
    end

    # Detail for `is_mobproxy`. Paid plans and a free key's full answers.
    def mobproxy
      @raw['mobproxy']
    end

    # Detail for `is_pubproxy`. Paid plans and a free key's full answers.
    def pubproxy
      @raw['pubproxy']
    end

    # Detail for `is_hosting`. Paid plans and a free key's full answers.
    def hosting
      @raw['hosting']
    end

    # Detail for `is_cdn`. Paid plans and a free key's full answers.
    def cdn
      @raw['cdn']
    end

    # Detail for `is_bot`: whose bot uses the address (`provider`,
    # `provider_name`), its bots as their user agents name them (`agents`), what
    # they do (`categories`) and whether the operator vouches for the address
    # (`verified`, `identity`, `verified_by`). Paid plans and a free key's full
    # answers.
    def bot
      @raw['bot']
    end

    # Detail for `is_carrier`. Paid plans and a free key's full answers.
    def carrier
      @raw['carrier']
    end

    # Detail for `is_satellite`. Paid plans and a free key's full answers.
    def satellite
      @raw['satellite']
    end

    # Detail for `is_ssh`. Paid plans and a free key's full answers.
    def ssh
      @raw['ssh']
    end

    # Detail for `is_smtp`. Paid plans and a free key's full answers.
    def smtp
      @raw['smtp']
    end

    # Detail for `is_web`: a row per port that answered, lowest first. Paid
    # plans and a free key's full answers.
    def web
      @raw['web']
    end

    # Detail for `is_dns_resolver`. Paid plans and a free key's full answers.
    def dns_resolver
      @raw['dns_resolver']
    end

    # Detail for `is_bittorrent`. Paid plans and a free key's full answers.
    def bittorrent
      @raw['bittorrent']
    end

    # Where the address is, as a wire hash (`result.location['country']`). Every
    # answer; the city and finer members on paid plans and a free key's full
    # answers.
    def location
      @raw['location']
    end

    # The network announcing the address, from IP ASN, as a wire hash
    # (`result.asn['name']`), with asn 0 where none does. Every answer; the
    # network's type on paid plans and a free key's full answers.
    def asn
      @raw['asn']
    end

    # Who uses the address, from IP Company, as a wire hash, or nil when your
    # plan does not include it. Paid plans and a free key's full answers: the
    # basics carry no company.
    def company
      @raw['company']
    end

    # The name the address's reverse DNS (PTR) record points to in IP RDNS,
    # empty when it has none. Every answer.
    def hostname
      @raw['hostname']
    end

    # Where to report abuse, from IP Abuse Contact, as a wire hash, or nil when
    # your plan does not include it. Paid plans and a free key's full answers:
    # the basics carry no abuse contact.
    def abuse
      @raw['abuse']
    end

    # IP Whois's most specific record covering the address. Paid plans and a
    # free key's full answers.
    def whois
      @raw['whois']
    end

    # IP RWHOIS's most specific network covering the address. Paid plans and a
    # free key's full answers.
    def rwhois
      @raw['rwhois']
    end

    # How many domains IP Hosted Domains finds on the address, and the 10 most
    # popular, as `{'total' => n, 'domains' => [...]}`: `domains` is `[]` when
    # none does. Paid plans and a free key's full answers.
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
    # lookup sent an agent and the answer has every field (a paid plan, or a
    # free key's full answers); nil on a bogon, which is answered locally.
    def user_agent
      @raw['user_agent']
    end

    # On answers to a key on the free plan only: false while its organization's
    # lookups of the UTC day answer every field, true once those are used and
    # the answer has the basics; nil on any other answer.
    def trial_expired
      @raw['trial_expired']
    end

    # `trial_expired` with an absent member read as false.
    def trial_expired?
      @raw['trial_expired'] == true
    end

    # On answers to a key on a paid plan only: false while the answer has every
    # field, true once its organization's overage cap is reached and the answer
    # has the basics, which is not billed; nil on any other answer.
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
