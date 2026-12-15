# frozen_string_literal: true

module InternetData
  # What a lookup of a domain answers.
  #
  # As with {Result}, an absent member is one your plan does not include, and
  # reads as `nil`, never as false: the basics are whether the domain is
  # registered and which record types it has, and a paid plan adds more: the
  # records themselves, the network announcing each address, the other domains
  # on its first IPv4 address, the domains naming it their nameserver or mail
  # server, its company, its organization's IP ranges, Disposable Domain, its
  # home page and the domains redirecting or linking to it, each on a plan that
  # includes it. Each flag has the three readers {Result}'s have:
  # `is_disposable`, `disposable?` and `included?(:is_disposable)`.
  class DomainResult
    include Answer

    # The domain, lowercase and in punycode.
    def domain
      @raw['domain']
    end

    # Whether it is a registered domain (Domain List). Every answer.
    def is_registered
      @raw['is_registered']
    end

    # `is_registered` with an absent member read as false.
    def registered?
      @raw['is_registered'] == true
    end

    # Whether it is a disposable email domain (Disposable Domain), or nil when
    # your plan does not include it. On a paid plan.
    def is_disposable
      @raw['is_disposable']
    end

    # `is_disposable` with an absent member read as false.
    def disposable?
      @raw['is_disposable'] == true
    end

    # Whether it has A records. Every answer.
    def has_a
      @raw['has_a']
    end

    # `has_a` with an absent member read as false.
    def has_a?
      @raw['has_a'] == true
    end

    # Whether it has AAAA records. Every answer.
    def has_aaaa
      @raw['has_aaaa']
    end

    # `has_aaaa` with an absent member read as false.
    def has_aaaa?
      @raw['has_aaaa'] == true
    end

    # Whether it has MX records. Every answer.
    def has_mx
      @raw['has_mx']
    end

    # `has_mx` with an absent member read as false.
    def has_mx?
      @raw['has_mx'] == true
    end

    # Whether it has NS records. Every answer.
    def has_ns
      @raw['has_ns']
    end

    # `has_ns` with an absent member read as false.
    def has_ns?
      @raw['has_ns'] == true
    end

    # Whether it has a CNAME record. Every answer.
    def has_cname
      @raw['has_cname']
    end

    # `has_cname` with an absent member read as false.
    def has_cname?
      @raw['has_cname'] == true
    end

    # Its records in Domain DNS, up to 100 a type, as a wire hash
    # (`result.dns['mx']`). On a paid plan.
    def dns
      @raw['dns']
    end

    # The network announcing each address in `dns.a` and then `dns.aaaa`, from
    # IP ASN, as wire hashes (`result.hosting.first['asn']['name']`); `[]` where
    # it resolves to none. On a paid plan that includes it.
    def hosting
      @raw['hosting']
    end

    # From Reverse IP, as a wire hash: the other registered domains on its first
    # IPv4 address (`ip`), how many (`total`) and up to 10, the most popular
    # first (`domains`). On a paid plan that includes it.
    def reverse_ip
      @raw['reverse_ip']
    end

    # The same answer as {#reverse_ip}, which replaces it; served beside it
    # until a later major.
    #
    # @deprecated Use {#reverse_ip}.
    def cohosted_domains
      @raw['cohosted_domains']
    end

    # Its organization's IP ranges, from Domain IP Ranges, as a wire hash:
    # `domain` (its main one where the organization has several),
    # `redirects_to`, `total` (how many ranges it holds, across every domain in
    # `domains`), `ipv4`, `domains` (each of the organization's domains its
    # ranges are listed under, with its own `domain`, `total` and `ipv4`) and
    # `ranges`, each with a `domain` for the one it is listed under. `domains`
    # and a range's `domain` are absent when the answer does not carry them. On
    # a paid plan that includes it.
    def ip_ranges
      @raw['ip_ranges']
    end

    # Detail for `is_disposable`, `{}` when it is false. On a paid plan.
    def disposable
      @raw['disposable']
    end

    # What our crawl last read of its home page, as a wire hash: `url`, `title`,
    # `description`, `last_seen` and the external hosts it links to (`links`),
    # each empty where it holds none. On a paid plan that includes it.
    def web
      @raw['web']
    end

    # The registered domains whose home page redirects to it, as a wire hash:
    # how many (`total`) and up to 10, the most popular first (`domains`). On a
    # paid plan that includes it.
    def redirects
      @raw['redirects']
    end

    # The registered domains whose home page links to it, as a wire hash: how
    # many (`total`) and up to 10, the most popular first (`domains`). On a paid
    # plan that includes it.
    def backlinks
      @raw['backlinks']
    end

    # From Reverse NS, as a wire hash: the registered domains using it as their
    # nameserver, how many (`total`) and up to 10, the most popular first
    # (`domains`). On a paid plan that includes it.
    def reverse_ns
      @raw['reverse_ns']
    end

    # From Reverse MX, as a wire hash: the registered domains using it as their
    # mail server, how many (`total`) and up to 10, the most popular first
    # (`domains`). On a paid plan that includes it.
    def reverse_mx
      @raw['reverse_mx']
    end

    # The company IP Company names by the domain, else by its registrable
    # domain, as a wire hash: `name`, `domain`, `type` and `country`, each `''`
    # where it names none. On a paid plan that includes it.
    def company
      @raw['company']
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
      "#<#{self.class} domain=#{domain.inspect} is_registered=#{is_registered.inspect}>"
    end
  end
end
