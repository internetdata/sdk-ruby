# frozen_string_literal: true

require 'ipaddr'

module InternetData
  # Addresses that are reserved rather than routed, answered here rather than on
  # the network.
  module Bogon
    # The objects every answer carries, by the spec's model for each. A bogon
    # answers each with every member its model has, empty.
    OBJECTS = {
      'location' => 'Location', 'asn' => 'Asn', 'company' => 'Company', 'abuse' => 'AbuseContact',
      'whois' => 'Whois', 'rwhois' => 'Rwhois', 'reverse_ip' => 'ReverseIp',
      'hosted_domains' => 'HostedDomains'
    }.freeze

    # A member's empty value, by the type the spec gives it.
    EMPTY = { String: '', Integer: 0, Float: 0, Boolean: false, 'Array<String>': [] }.freeze

    module_function

    # Whether an address is a bogon: private, loopback, link-local,
    # documentation, multicast or otherwise not routable on the public internet,
    # including the IPv6 equivalents and the 6to4 and Teredo ranges that wrap
    # them. An IPv6 address is judged without its zone (`fe80::1%eth0`).
    def bogon?(ip)
      # Not {readable?}: a byte that is no UTF-8 in the zone goes with the zone.
      return false unless ip.to_s.encoding.ascii_compatible?

      addr = parse(unzoned(ip.to_s))
      return false if addr.nil?

      addr = addr.native if addr.ipv4_mapped?
      (addr.ipv4? ? v4 : v6).any? { |range| range.include?(addr) }
    end

    # Whether `ip` reads as one IP address, an IPv6 one with a zone included; a
    # prefix is not one, nor an address in brackets.
    def address?(ip)
      return false unless readable?(ip.to_s)

      text = unzoned(ip.to_s)
      text.match?(PLAIN_ADDRESS) && !parse(text).nil?
    end

    # Whether `ip` can be written as UTF-8, which a batch's body holds.
    #
    # @api private
    def utf8?(ip)
      ip.to_s.encoding.ascii_compatible? && ip.to_s.dup.force_encoding(Encoding::UTF_8).valid_encoding?
    end

    # Whether `text` can be searched at all: a UTF-16 one raises
    # Encoding::CompatibilityError from every test against ASCII.
    #
    # @api private
    def readable?(text)
      text.valid_encoding? && text.encoding.ascii_compatible?
    end

    # The IPv4 address an IPv4-mapped IPv6 address (::ffff:a.b.c.d, in any
    # spelling) carries, dotted, and any other address as given. A server
    # listening on :: sees every IPv4 visitor in that form, which read whole is
    # inside ::ffff:0:0/96, so judging it whole would answer every such visitor
    # locally as a bogon. ::a.b.c.d is IPv4-compatible rather than mapped, and
    # stays IPv6: IPAddr#native alone would unwrap that too.
    def unmapped(ip)
      addr = ip.to_s.include?(':') ? parse(ip) : nil
      addr&.ipv4_mapped? ? addr.native.to_s : ip
    end

    # The address `ip` stands for, as the text a lookup caches, shares a request on
    # and sends: an IPv4-mapped address as the IPv4 address it carries, and any
    # other IPv6 address in its canonical text (RFC 5952: lowercase, no leading
    # zeros, the first longest run of two or more zero groups as `::`), since each
    # spelling of one address would be an entry and a request of its own. An IPv4
    # address, an address with a zone or in brackets and a string that is no
    # address are as given. So is a bogon, whose answer carries that text, bar an
    # IPv4-mapped one with no zone.
    #
    # `IPAddr#to_s` writes the canonical text. Its one departure is `::a:b` and
    # `::ffff:a:b` with a dotted tail, and those are a bogon and a mapped address.
    #
    # @api private
    def carried(ip)
      # An IPAddr, as a database's inet column hands one, is its text, and a
      # prefix of one is written as a prefix, to be refused as one.
      ip = text_of(ip) if ip.is_a?(IPAddr)
      return ip unless readable?(ip.to_s)
      return ip if ip.to_s.include?('%') && bogon?(ip)

      text = unmapped(ip)
      return text unless text.is_a?(String) && text.include?(':') && text.match?(PLAIN_ADDRESS)

      addr = parse(text)
      return text unless addr&.ipv6?

      # Judged only where the two differ: bogon? tests every range, and an
      # address is usually canonical already.
      canonical = addr.to_s
      canonical == text || bogon?(text) ? text : canonical
    end

    # The one text a public address is counted under, whatever its spelling, or nil
    # for a bogon, an address with a zone and a string that is no address.
    #
    # @api private
    def public_address(ip)
      return nil if !readable?(ip) || ip.include?('%')

      text = carried(ip)
      return nil unless text.match?(PLAIN_ADDRESS) && parse(text) && !bogon?(text)

      text
    end

    # What an address is written with, bar a zone or brackets IPAddr also reads.
    PLAIN_ADDRESS = /\A[\h:.]+\z/
    private_constant :PLAIN_ADDRESS

    # The answer a bogon gets, in the shape the API answers one on a paid plan:
    # every flag present and false, every detail present and empty, the objects
    # every answer carries with every member empty, an empty hostname, and
    # `is_bogon` true.
    #
    # Deliberately that WIDEST shape regardless of your plan, so do not infer
    # which fields your plan includes from a bogon answer.
    def result(ip)
      # A copy: the answer is frozen all the way down, and the string is the caller's.
      raw = { 'ip' => ip.to_s.dup, 'is_bogon' => true }
      Result::FLAGS.each { |flag| raw[flag] = false }
      Result::DETAILS.each { |detail| raw[detail] = {} }
      Result::DETAIL_LISTS.each { |detail| raw[detail] = [] }
      OBJECTS.each { |name, model| raw[name] = empty(InternetData.const_get(model)) }
      raw['hostname'] = ''
      Result.new(raw)
    end

    def text_of(addr)
      full = addr.ipv4? ? 32 : 128
      addr.prefix == full ? addr.to_s : "#{addr}/#{addr.prefix}"
    end

    def empty(model)
      model.openapi_types.to_h { |attr, type| [model.attribute_map[attr].to_s, EMPTY.fetch(type).dup] }
    end

    # Parsed on first use rather than at load: a consumer that never looks an
    # address up should not pay for the table.
    def v4
      @v4 ||= Bogons::V4.map { |cidr| IPAddr.new(cidr) }.freeze
    end

    def v6
      @v6 ||= Bogons::V6.map { |cidr| IPAddr.new(cidr) }.freeze
    end

    # The one spelling IPAddr refuses and the API reads: a `::` standing for the
    # single group before five others and a dotted tail, as in `::1:2:3:4:5:1.2.3.4`.
    LONE_LEADING_GAP = /\A::(?=(?:\h{1,4}:){5}\d+\.[\d.]+\z)/
    private_constant :LONE_LEADING_GAP

    def parse(ip)
      text = ip.to_s
      # IPAddr accepts a prefix, and "10.0.0.0/8" is not an address. A byte that
      # is no UTF-8 raised a raw ArgumentError out of its parser.
      return nil if !text.valid_encoding? || text.include?('/')

      IPAddr.new(text.sub(LONE_LEADING_GAP, '0:'))
    rescue IPAddr::Error
      nil
    end

    # `text` without its zone, which names the interface a link-local peer came
    # through and is no part of the address. Cut here, since IPAddr reads a zone of
    # letters, digits and `_` alone, and an interface can be `br-lan` or
    # `eth0.100`. A `]` closing a bracketed address stays, and a prefix, which holds
    # a `/`, is left whole to be refused as one.
    #
    # @api private
    def unzoned(text)
      at = text.index('%')
      return text if at.nil? || at == text.length - 1 || text.include?('/') || !text[0, at].include?(':')

      text.start_with?('[') && text.end_with?(']') ? "#{text[0, at]}]" : text[0, at]
    end

    private_class_method :empty, :v4, :v6, :parse, :text_of
  end
end
