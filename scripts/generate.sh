#!/bin/bash

# Regenerates the wire layer from the PINNED spec in spec/openapi.yaml.
#
# The generator runs in its official container, so nothing has to be installed
# locally, and it reads the committed spec rather than a URL, so the build is
# reproducible and offline. Refresh the spec with scripts/download-spec.sh, run
# this, and commit both together so a reviewer sees which spec produced which
# client.
#
# The output is COMMITTED. A gem installs from source with no build step, so a
# gitignored client would ship a package that cannot require itself.

set -euo pipefail

cd "$(dirname "$0")/.."

GENERATOR_IMAGE="${GENERATOR_IMAGE:-openapitools/openapi-generator-cli:v7.25.0}"

PROPS="gemName=internetdata,moduleName=InternetData,hideGenerationTimestamp=true"

# The spec's `Error` schema is the API's `{rc}` envelope. Left alone it generates
# InternetData::Error, which is the name Ruby convention reserves for a gem's own
# exception base class, so the two would be the same constant.
MODELS="Error=ErrorEnvelope"

# The three v2 wrapper schemas are inline in the spec, so the generator names them
# after the operation and status code (ListDatabases200Response). They are public
# API here. --model-name-mappings does NOT reach an inline schema; only
# --inline-schema-name-mappings does, keyed by the generator's own placeholder name.
NAMES="listDatabases_200_response=DatabaseList"
NAMES="${NAMES},listDownloads_200_response=DownloadList"
NAMES="${NAMES},databaseChecksumV2_200_response=DatabaseChecksumsResponse"

# Every generated class is public here, so only the database API and the schemas
# this library reads are selected: the client builds the other requests itself,
# and a file that is never written cannot be left behind stale.
SELECT="apis=DatabaseV2"
SELECT="${SELECT},models=Database:DatabaseVersion:DatabaseMetadata:DatabaseMetadataColumn"
SELECT="${SELECT}:DbChecksums:Download:Error:DatabaseList:DownloadList:DatabaseChecksumsResponse"
# The two named enums. A schema reachable from a selected model is NOT pulled in
# automatically - leave them out and the deserializer const_gets a class that
# was never written.
SELECT="${SELECT}:DatabaseFormat:Standing"
# The four answers client.oauth returns. The Authorization API and the IAM tags
# are NOT selected: every generated class is public here, so this gem never ships
# a wire class for them. client.oauth builds its own requests.
SELECT="${SELECT}:OauthMetadata:DeviceAuthorization:TokenResponse:ClientRegistration"
# What the lookups read: each answer and every schema it reaches, which the
# client checks a served answer against, the batch's entry error, and the
# entitlement my_entitlement returns. The Lookup and Entitlement tags are not
# selected: the client builds those requests itself, and a batch queues them.
SELECT="${SELECT}:LookupResponse:ClassDetail:ProxyDetail:IspproxyDetail:PubproxyDetail:CarrierDetail:SatelliteDetail"
SELECT="${SELECT}:SshDetail:SmtpDetail:WebDetail:DnsResolverDetail:BitTorrentDetail:Location:Asn:Company"
SELECT="${SELECT}:AbuseContact:Whois:Rwhois:ReverseIp:HostedDomains:AsnLookupResponse:AsnPrefix:ReverseAsn:AsnHostedDomains:DomainLookupResponse"
SELECT="${SELECT}:DomainDns:DnsAddressRecord:DnsMxRecord:DnsNsRecord:DnsCnameRecord:DomainIpRanges"
SELECT="${SELECT}:DomainIpRange:DomainIpRangesDomain:DisposableDetail:DomainHost:DomainReverseIp:CohostedDomains:DomainReverseNs:DomainReverseMx:DomainCompany"
SELECT="${SELECT}:DomainWeb:DomainWebLinks:DomainRedirects"
SELECT="${SELECT}:DomainBacklinks:BatchLookupError:BotDetail:UserAgentVerdict:PlaceDetail"
SELECT="${SELECT}:Entitlement:EntitlementApikey:EntitlementPlan:EntitlementUsage"
SELECT="${SELECT},supportingFiles,apiTests=false,modelTests=false,apiDocs=false,modelDocs=false"

# The two `mslm:` members of TokenResponse would otherwise surface as
# `mslm_apikey_id` and `mslm_apikey`.
PROPERTIES="mslm:apikey_id=apikey_id,mslm:apikey=apikey"

rm -rf .gen
mkdir -p .gen

docker run --rm \
    -v "$PWD/spec:/spec:ro" \
    -v "$PWD/.gen:/out" \
    "$GENERATOR_IMAGE" generate \
    -i /spec/openapi.yaml \
    -g ruby --library typhoeus \
    -o /out \
    --model-name-mappings "$MODELS" \
    --inline-schema-name-mappings "$NAMES" \
    --name-mappings "$PROPERTIES" \
    --global-property "$SELECT" \
    --additional-properties="$PROPS" \
    >/dev/null

# Only the wire layer is taken. The generator also emits lib/internetdata.rb and
# lib/internetdata/version.rb, which are OURS, plus a gemspec, Gemfile, Rakefile,
# README, rubocop config, travis and gitlab CI files and an rspec suite - all of
# which would overwrite the repo if the output were unpacked over it.
# The generator writes `defined?(Rails) ? Rails.logger : ...` into
# configuration.rb, and that file lives inside `module InternetData` - so the
# bare constant resolves to InternetData::Rails first, which EXISTS as soon as
# the internetdata-rails gem is loaded. And a ::Rails without a logger is no
# Rails app: railties' minitest plugin defines a bare one in any bundle holding
# railties, so building a client raised NoMethodError. Re-applied here rather
# than by hand, because a hand-fix to a generated file survives exactly until
# the next regeneration.
function patch_rails_constant() {
    local configuration=".gen/lib/internetdata/configuration.rb"
    sed -i 's|defined?(Rails) ? Rails.logger|defined?(::Rails) \&\& ::Rails.respond_to?(:logger) ? ::Rails.logger|' \
        "$configuration"
    if ! grep -q 'defined?(::Rails) && ::Rails.respond_to?(:logger) ? ::Rails.logger' "$configuration" ; then
        echo "could not patch the Rails logger in ${configuration}: its line changed shape" >&2
        exit 1
    fi
}

# A value the API adds to a closed vocabulary in an ANSWER (a tier, a standing,
# a license type, a format, an outcome) comes back as served. The generated
# readers refuse one: a named enum's build_from_hash raises, and an inline
# enum's setter fails, so the whole answer was a server_error, in every installed
# release, the day the API added a value. Transport.check_type! still refuses a
# wrong TYPE, and DatabaseApi#check_format! still refuses an unpublished format
# in a request before the network.
function open_response_enums() {
    local models=.gen/lib/internetdata/models
    perl -0pi \
        -e 's/^      return value if (\w+)\.all_vars\.include\?\(value\)\n      raise "Invalid ENUM value #\{value\} for class #\1"\n/      value\n/mg;' \
        -e 's/^      validator = EnumAttributeValidator\.new\([^\n]*\n      unless validator\.valid\?\(\w+\)\n        fail ArgumentError, "invalid value for [^\n]*\n      end\n//mg' \
        "$models"/*.rb
    if grep -q -e 'Invalid ENUM value' -e '^      validator = EnumAttributeValidator' "$models"/*.rb ; then
        echo "could not open the response enums: a generated reader changed shape" >&2
        exit 1
    fi
}

# The spec names the tiers that include each field. Those names can change
# while a gem stays installed. Keep the values the API sends in the models.
function describe_plan_fields() {
    local models=.gen/lib/internetdata/models
    sed -E -i '/^[[:space:]]*#/ {
        s/On a paid plan; its `confidence` on the max tier\./On a paid plan. Some plans include `confidence`./
        s/When the request sent `user_agent`, from the scale tier,/When the plan includes this field and the request sent `user_agent`,/
        s/(From the scale|On the max) tier\./On a paid plan that includes it./g
    }' "$models"/*.rb
    if grep -Ei '^[[:space:]]*#.*(starter|scale|max) tier\b' "$models"/*.rb ; then
        echo "a generated description still names a tier" >&2
        exit 1
    fi
}

patch_rails_constant
open_response_enums
describe_plan_fields
rm -rf lib/internetdata/{api,models} lib/internetdata/{api_client,api_error,api_model_base,configuration}.rb
cp -R .gen/lib/internetdata/api lib/internetdata/api
cp -R .gen/lib/internetdata/models lib/internetdata/models
for f in api_client api_error api_model_base configuration ; do
    cp ".gen/lib/internetdata/${f}.rb" "lib/internetdata/${f}.rb"
done

rm -rf .gen
echo "regenerated the wire layer under lib/internetdata from spec/openapi.yaml"
grep -m1 '^  version:' spec/openapi.yaml
