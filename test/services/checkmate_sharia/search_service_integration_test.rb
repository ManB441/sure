require "test_helper"

# Verifies that ShariaScope search loads through Sure's Zeitwerk autoloader and
# is callable in-process with the production registry. Read-only: no database
# rows, network, routes or UI are involved.
class CheckmateSharia::SearchServiceIntegrationTest < ActiveSupport::TestCase
  setup do
    @registry = CheckmateSharia::Registry.new
    @search = CheckmateSharia::SearchService.new(registry: @registry)
  end

  test "services autoload from app/services under the Rails autoloader" do
    service_dir = Rails.root.join("app/services/checkmate_sharia")

    assert_nothing_raised { Rails.autoloaders.main.eager_load_dir(service_dir.to_s) }
    assert_equal service_dir.join("search_service.rb").to_s,
                 Object.const_source_location("CheckmateSharia::SearchService").first
    assert_operator CheckmateSharia::SearchService::InvalidFilter, :<, CheckmateSharia::SearchService::InvalidQuery
  end

  test "registry baseline is preserved and no policy is active" do
    assert_equal 19, @registry.rules.size
    assert_equal 85, @registry.questions.size
    assert_equal 2, @registry.policies.size
    assert_empty @registry.active_policies
  end

  test "boolean search returns candidate rule records" do
    assert_equal %w[R01 R09 R10], @search.search(query: "gold").map { |rule| rule["rule_id"] }
    assert_equal %w[R01 R09 R10], @search.search(query: "الذَّهَب").map { |rule| rule["rule_id"] }
    assert_equal %w[R11], @search.search(query: "rental AND property", category: "property").map { |rule| rule["rule_id"] }

    results = @search.search(query: "", policy_id: "cash_endpoint_v1")
    assert results.none? { |rule| rule["executable"] }
    assert results.all?(&:frozen?)
  end

  test "search candidates resolve to exact versioned evidence without authorizing calculation" do
    candidate = @search.search(query: "rental", category: "property").first
    evidence = CheckmateSharia::EvidenceService.new(registry: @registry)
                                               .lookup(rule_id: candidate["rule_id"], version: candidate["version"])

    assert_equal [ "R11", 1 ], evidence.values_at("rule_id", "version")
    assert_equal false, evidence["applied_eligible"]
    assert_equal false, evidence["calculation_authorized"]
    assert evidence["evidence"].all? { |item| item["source"].present? }
  end

  test "context service invokes search through the Rails-loaded constants" do
    result = CheckmateSharia::ContextService.new(registry: @registry)
                                            .retrieve(category: "property", facts: {}, required_fields: [ "property_purpose" ])

    assert_includes result["candidate_rule_ids"], "R11"
    assert_equal [ "property_purpose" ], result["missing_fields"]
    assert_equal false, result["calculation_authorized"]
  end

  test "invalid input fails closed without echoing the query" do
    error = assert_raises(CheckmateSharia::SearchService::InvalidQuery) do
      @search.search(query: "balance 12345 (unclosed")
    end
    refute_includes error.message, "12345"

    assert_raises(CheckmateSharia::SearchService::InvalidFilter) { @search.search(query: "", category: "metal") }
    assert_raises(CheckmateSharia::SearchService::InvalidFilter) { @search.search(query: "", policy_id: "guided") }
  end

  test "no public route exposes ShariaScope search" do
    paths = Rails.application.routes.routes.map { |route| route.path.spec.to_s }
    assert paths.none? { |path| path.match?(/sharia/i) }
  end
end
