# frozen_string_literal: true

require_relative 'test_helper'
require 'internetdata/middleware'

# What the middleware refuses where it is built: a condition that blocked every answer or raised on every
# request. Every comparison with NaN is false, so a NaN limit held for every answer (`gte`, `gt`, `lte` and
# `lt` alike) and a bound with no limit narrowed nothing. Each was measured on 3.6.0.
class MiddlewareConditionTest < Minitest::Test
  include TestHelper

  PUBLIC_IP = '8.8.8.8'
  Req = Struct.new(:headers, :ip)
  SELECTORS = InternetData::Middleware::Selectors.new do |request|
    InternetData::Middleware::RequestView.new(header: ->(_name) {}, framework_ip: -> { request.ip })
  end

  def setup
    Typhoeus::Expectation.clear
  end

  def teardown
    Typhoeus::Expectation.clear
  end

  def core(**options)
    InternetData::Middleware::Core.new(SELECTORS.default, **options)
  end

  def request
    Req.new({}, PUBLIC_IP)
  end

  def serving(asn)
    body = answer(PUBLIC_IP, 'asn' => TestHelper.answer(PUBLIC_IP).fetch('asn').merge('asn' => asn))
    calls = stub_lookups(PUBLIC_IP => { body: body })
    [InternetData::Client.new(cache: false, retries: 0), calls]
  end

  BAD_CONDITIONS = {
    'a bound of nil' => { asn: { asn: { gte: nil } } },
    'a bound with both ends nil' => { asn: { asn: { gte: nil, lte: nil } } },
    'a bound with no limit beside a real term' => { is_tor: true, asn: { asn: { gte: nil } } },
    'a NaN gte' => { asn: { asn: { gte: Float::NAN } } },
    'a NaN gt' => { asn: { asn: { gt: Float::NAN } } },
    'a NaN lte' => { asn: { asn: { lte: Float::NAN } } },
    'a NaN lt' => { asn: { asn: { lt: Float::NAN } } },
    'a NaN gte under string keys' => { 'asn' => { 'asn' => { 'gte' => Float::NAN } } },
    'an infinite lte' => { asn: { asn: { lte: Float::INFINITY } } },
    'a string limit' => { asn: { asn: { gte: 'x' } } },
    'a numeric string limit' => { asn: { asn: { gte: '5' } } },
    'a true limit' => { asn: { asn: { gte: true } } },
    'a false limit' => { asn: { asn: { gte: false } } },
    'an array limit' => { asn: { asn: { gte: [] } } },
    'a range limit' => { asn: { asn: { gte: 1..9 } } },
    'a complex limit' => { asn: { asn: { gte: Complex(1, 1) } } },
    'a bad limit in one condition of a list' => [{ is_tor: true }, { asn: { asn: { gte: 'x' } } }],
    'a string' => 'x',
    'a number' => 5,
    'true' => true,
    'an object' => Object.new,
    'a list holding a string' => [{ is_tor: true }, 'x'],
    'a list holding a list' => [[{ is_tor: true }]],
    'an empty list' => [],
    'a list of nothing' => [nil, false],
  }.freeze

  def test_a_condition_that_cannot_work_is_refused_where_the_middleware_is_built
    BAD_CONDITIONS.each do |name, condition|
      assert_raises(ArgumentError, name) { core(block_condition: condition) }
    end
  end

  def test_a_refused_bound_names_its_member_path_and_its_limit
    error = assert_raises(ArgumentError) { core(block_condition: { asn: { asn: { gte: Float::NAN } } }) }

    assert_match(/the bound asn\.asn has a gte that is not a finite number: NaN/, error.message)

    error = assert_raises(ArgumentError) { core(block_condition: { asn: { asn: { gte: nil } } }) }

    assert_match(/the bound asn\.asn sets no limit/, error.message)
  end

  # The same harness reads the well-formed conditions the refused ones were cut from.
  def test_the_conditions_the_refused_ones_were_cut_from_build_and_block
    [{ asn: { asn: { gte: 9000 } } }, { asn: { asn: { gte: nil, lte: 9100 } } }, { asn: { asn: { gt: 9008.5 } } },
     { asn: { asn: { 'lt' => 9010r } } }, [{ is_tor: true }, { asn: { asn: { gte: 9009 } } }]].each do |condition|
      client, calls = serving(9009)
      lookup = core(block_condition: condition, client: client).evaluate(request)

      assert_equal 1, calls.length, condition.inspect
      assert_predicate lookup, :blocked?, condition.inspect
      Typhoeus::Expectation.clear
    end
  end

  def test_a_bound_that_the_answer_misses_passes
    [{ asn: { asn: { gte: 9010 } } }, { asn: { asn: { lt: 9009 } } }, { asn: { asn: { gt: 9009, lte: 9100 } } }].each do |condition|
      client, = serving(9009)
      lookup = core(block_condition: condition, client: client).evaluate(request)

      refute_predicate lookup, :blocked?, condition.inspect
      Typhoeus::Expectation.clear
    end
  end
end
