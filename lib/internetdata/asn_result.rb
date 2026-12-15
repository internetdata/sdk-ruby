# frozen_string_literal: true

module InternetData
  # What a lookup of an AS answers.
  #
  # As with {Result}, an absent member is one your plan does not include, and
  # reads as `nil`, never as 0 or an empty string: the basics are the AS's
  # registration (`asn`, `name`, `country`, `registry`, `allocated`, `domain`),
  # and a paid plan adds more. `whois` and `prefixes` are the wire values
  # with their original string keys, as are `reverse_asn` and the neighbor lists.
  class AsnResult
    include Answer

    # The AS number.
    def asn
      @raw['asn']
    end

    # Its operator.
    def name
      @raw['name']
    end

    # The country its registry assigned it to.
    def country
      @raw['country']
    end

    # The registry that allocated it.
    def registry
      @raw['registry']
    end

    # When it was allocated.
    def allocated
      @raw['allocated']
    end

    # Its operator's domain.
    def domain
      @raw['domain']
    end

    # The kind of network it runs, or nil when your plan does not include it.
    # On a paid plan.
    def type
      @raw['type']
    end

    # IPv4 addresses it announces. On a paid plan.
    def num_ips
      @raw['num_ips']
    end

    # IPv4 prefixes it announces. On a paid plan.
    def num_prefixes4
      @raw['num_prefixes4']
    end

    # IPv6 prefixes it announces. On a paid plan.
    def num_prefixes6
      @raw['num_prefixes6']
    end

    # Its announcements RPKI calls valid. On a paid plan.
    def rpki_valid
      @raw['rpki_valid']
    end

    # Its announcements RPKI calls invalid. On a paid plan.
    def rpki_invalid
      @raw['rpki_invalid']
    end

    # Its announcements with no RPKI record. On a paid plan.
    def rpki_not_found
      @raw['rpki_not_found']
    end

    # Its ASN Whois record, every column, empty where the registry states
    # nothing. On a paid plan.
    def whois
      @raw['whois']
    end

    # What it announces, IPv4 then IPv6, up to 20000 a family, each with its
    # RPKI status. On a paid plan.
    def prefixes
      @raw['prefixes']
    end

    # Its rank in ASN Extended by customer cone, 1 the largest; 0 for an AS seen
    # in no AS path. On a paid plan that includes it.
    def rank
      @raw['rank']
    end

    # Whether it is one of the transit-free networks at the top of the
    # hierarchy. On a paid plan that includes it.
    def tier1
      @raw['tier1']
    end

    # `tier1` with an absent member read as false.
    def tier1?
      @raw['tier1'] == true
    end

    # How many AS numbers it gets transit from. On a paid plan that includes it.
    def num_upstreams
      @raw['num_upstreams']
    end

    # Those AS numbers, ascending, up to 20000. On a paid plan that includes it.
    def upstreams
      @raw['upstreams']
    end

    # How many AS numbers it exchanges its own and its customers' routes with.
    # On a paid plan that includes it.
    def num_peers
      @raw['num_peers']
    end

    # Those AS numbers, ascending, up to 20000. On a paid plan that includes it.
    def peers
      @raw['peers']
    end

    # How many AS numbers it provides transit to. On a paid plan that includes
    # it.
    def num_downstreams
      @raw['num_downstreams']
    end

    # Those AS numbers, ascending, up to 20000. On a paid plan that includes it.
    def downstreams
      @raw['downstreams']
    end

    # How many registered domains it hosts (`total`) and the 10 most popular
    # (`domains`), from Reverse ASN, with the wire's string keys. On a paid plan
    # that includes it.
    def reverse_asn
      @raw['reverse_asn']
    end

    # The same answer as {#reverse_asn}, which replaces it; served beside it
    # until a later major.
    #
    # @deprecated Use {#reverse_asn}.
    def hosted_domains
      @raw['hosted_domains']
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
      "#<#{self.class} asn=#{asn.inspect} name=#{name.inspect}>"
    end
  end
end
