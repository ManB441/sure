# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "tempfile"
require_relative "../../app/services/checkmate_sharia/registry"
require_relative "../../app/services/checkmate_sharia/search_service"

# Builds small synthetic registries so expected result sets are exact and
# independent of religious content in the production registry.
module SearchFixture
  RULES = [
    { "rule_id" => "T01", "version" => 1, "category" => "cash", "source_ids" => [ "S1" ],
      "explanation_en" => "Cash savings in a bank account.",
      "keywords_ar" => [ "النُّقُود", "المدخرات" ], "keywords_en" => %w[cash bank],
      "evidence" => [ { "source_id" => "S1", "summary" => "Cash and savings held." } ] },
    { "rule_id" => "T02", "version" => 1, "category" => "bullion", "source_ids" => %w[S1 S2],
      "explanation_en" => "Gold bullion and silver coins.",
      "keywords_ar" => [ "الذهب", "الفضة" ], "keywords_en" => %w[gold silver bullion],
      "evidence" => [ { "source_id" => "S2", "summary" => "Weighed at 85 grams." } ] },
    { "rule_id" => "T03", "version" => 1, "category" => "jewelry", "source_ids" => [ "S2" ],
      "explanation_en" => "Gold jewelry worn for personal use.",
      "keywords_ar" => [ "الحلي", "الذهب" ], "keywords_en" => %w[jewelry gold],
      "evidence" => [] },
    { "rule_id" => "T04", "version" => 1, "category" => "rate", "source_ids" => [ "S2" ],
      "explanation_en" => "Candidate rate of two and a half percent.",
      "keywords_ar" => [ "نسبة الزكاة" ], "keywords_en" => %w[rate],
      "evidence" => [] },
    { "rule_id" => "T04", "version" => 2, "category" => "rate", "source_ids" => [ "S2" ],
      "explanation_en" => "Revised candidate rate wording.",
      "keywords_ar" => [ "نسبة الزكاة" ], "keywords_en" => %w[rate revised],
      "evidence" => [] },
    { "rule_id" => "T05", "version" => 1, "category" => "payments", "source_ids" => [],
      "explanation_en" => "Separate prior payments from the obligation.",
      "keywords_ar" => [ "مدفوعات" ], "keywords_en" => %w[payments separate],
      "evidence" => [] }
  ].freeze

  def self.data(rules: RULES)
    {
      "schema_version" => "test", "status" => "test",
      "sources" => { "S1" => { "institution" => "Synthetic One" }, "S2" => { "institution" => "Synthetic Two" } },
      "rules" => rules.map do |r|
        r.merge("review_status" => "draft", "executable" => false, "kind" => "religious_candidate", "required_inputs" => [],
                "evidence" => r["evidence"].map { |e| e.merge("verification_status" => "synthetic") })
      end,
      "profiles" => [
        { "policy_id" => "P1", "status" => "draft", "executable" => false, "rule_ids" => %w[T01 T04],
          "rule_versions" => { "T01" => 1, "T04" => 1 }, "source_ids" => [ "S1" ] },
        { "policy_id" => "P2", "status" => "draft", "executable" => false, "rule_ids" => %w[T04],
          "rule_versions" => { "T04" => 2 }, "source_ids" => [ "S2" ] }
      ],
      "questions" => [
        { "question_id" => "QX-01", "category" => "metal", "scope" => "asset", "field_key" => "metal_type",
          "input_type" => "single_choice", "rule_ids" => [ "T02" ], "options" => [ { "value" => "gold" }, { "value" => "unknown" } ] }
      ],
      "methodology_strategy" => {}
    }
  end

  def self.registry(**kw)
    Tempfile.create([ "search-registry", ".json" ]) do |f|
      f.write(JSON.generate(data(**kw)))
      f.flush
      return CheckmateSharia::Registry.new(path: f.path)
    end
  end
end

class CheckmateShariaSearchSyntheticTest < Minitest::Test
  Invalid = CheckmateSharia::SearchService::InvalidQuery
  InvalidFilter = CheckmateSharia::SearchService::InvalidFilter
  Service = CheckmateSharia::SearchService

  def setup
    @registry = SearchFixture.registry
    @search = Service.new(registry: @registry)
  end

  def ids(query, **opts) = @search.search(query: query, **opts).map { |r| r["rule_id"] }
  def keys(query, **opts) = @search.search(query: query, **opts).map { |r| [ r["rule_id"], r["version"] ] }
  def assert_invalid(query, klass = Invalid, **opts)
    assert_raises(klass, "expected #{query.inspect} to be rejected") { @search.search(query: query, **opts) }
  end

  # --- Boolean operators -------------------------------------------------
  def test_single_term
    assert_equal %w[T02 T03], ids("gold")
  end

  def test_implicit_and_equals_explicit_and
    assert_equal %w[T02], ids("gold silver")
    assert_equal ids("gold AND silver"), ids("gold silver")
  end

  def test_or
    assert_equal %w[T01 T02 T03], ids("cash OR gold")
  end

  def test_not_unary_and_binary
    assert_equal %w[T01 T04 T04 T05], ids("NOT gold")
    assert_equal %w[T03], ids("gold NOT silver")
    assert_equal ids("gold AND NOT silver"), ids("gold NOT silver")
    assert_equal %w[T02 T03], ids("NOT NOT gold")
  end

  def test_operators_case_insensitive
    assert_equal ids("cash OR gold"), ids("cash or gold")
    assert_equal ids("gold AND NOT silver"), ids("gold and not silver")
    assert_equal ids("cash OR gold"), ids("cash Or gold")
  end

  def test_quoted_operator_word_is_a_term
    # As a substring "and" also hits "candidate" (both T04 versions);
    # as a whole word only T01 evidence, T02 and T04v1 explanations.
    assert_equal %w[T01 T02 T04 T04], ids('"and"')
    assert_equal [ [ "T01", 1 ], [ "T02", 1 ], [ "T04", 1 ] ], keys('"and"', match: :whole_word)
  end

  # --- Precedence and parentheses ---------------------------------------
  def test_precedence_not_over_and_over_or
    assert_equal [ :or, [ :term, "cash" ], [ :and, [ :term, "gold" ], [ :not, [ :term, "silver" ] ] ] ],
                 Service.parse("cash OR gold AND NOT silver")
    assert_equal %w[T01 T03], ids("cash OR gold AND NOT silver")
  end

  def test_and_binds_tighter_than_or
    assert_equal %w[T01 T02], ids("cash OR gold AND silver")
    assert_equal %w[T02], ids("(cash OR gold) AND silver")
  end

  def test_not_applies_to_group
    assert_equal [ :not, [ :or, [ :term, "cash" ], [ :term, "gold" ] ] ], Service.parse("NOT (cash OR gold)")
    assert_equal %w[T04 T04 T05], ids("NOT (cash OR gold)")
  end

  def test_nested_parentheses
    assert_equal %w[T03], ids("((gold) AND (NOT (silver OR cash)))")
  end

  # --- Phrases ------------------------------------------------------------
  def test_exact_phrase_is_contiguous_and_ordered
    assert_equal %w[T02], ids('"gold bullion"')
    assert_empty ids('"bullion gold"')
    assert_equal %w[T02], ids("bullion gold") # unquoted = AND, order-free
  end

  def test_phrase_whitespace_is_normalized
    assert_equal %w[T02], ids("\"gold    bullion\"")
  end

  def test_typographic_and_guillemet_quotes
    assert_equal ids('"gold bullion"'), ids("“gold bullion”")
    assert_equal %w[T04 T04], ids("«نسبة الزكاة»")
  end

  def test_phrase_does_not_span_fields
    # "bank" and "cash" are separate keyword entries; no field contains "bank cash"
    assert_empty ids('"bank cash"')
  end

  # --- English / Unicode normalization -----------------------------------
  def test_case_insensitive_and_fullwidth
    assert_equal ids("gold"), ids("GOLD")
    assert_equal ids("gold"), ids("ＧＯＬＤ")
  end

  def test_unicode_whitespace_separates_terms
    assert_equal ids("gold silver"), ids("gold silver")
    assert_equal ids("gold silver"), ids("gold　silver")
    assert_equal ids("gold silver"), ids("gold\tsilver")
  end

  # --- Arabic --------------------------------------------------------------
  def test_arabic_diacritics_removed_both_sides
    assert_equal %w[T01], ids("النقود")      # stored with diacritics
    assert_equal %w[T02 T03], ids("الذَّهَبُ") # query with diacritics
  end

  def test_arabic_alef_variants_and_tatweel
    assert_equal %w[T02 T03], ids("إلذهب")
    assert_equal %w[T02 T03], ids("الذهــــب")
  end

  def test_arabic_taa_marbuta_and_alef_maqsura
    assert_equal %w[T04 T04], ids("الزكاه")
    assert_equal ids("الحلي"), ids("الحلى")
  end

  def test_persian_letters_fold_to_arabic
    assert_equal ids("الحلي"), ids("الحلی") # Persian yeh
  end

  def test_arabic_indic_digits
    assert_equal %w[T02], ids("٨٥")
    assert_equal %w[T02], ids("۸۵")
    assert_equal ids("85"), ids("٨٥")
  end

  def test_bidi_and_zero_width_marks_ignored
    assert_equal %w[T02 T03], ids("‏الذهب‎")
    assert_equal %w[T02 T03], ids("الذ​هب")
  end

  def test_arabic_with_english_operators_and_mixed_language
    assert_equal %w[T02], ids("الذهب AND الفضة")
    assert_equal %w[T01 T02 T03], ids("المدخرات OR الذهب")
    assert_equal %w[T03], ids("الذهب NOT الفضة")
    assert_equal %w[T02], ids("gold AND الفضة")
  end

  def test_arabic_phrase
    assert_equal %w[T04 T04], ids('"نسبة الزكاة"')
    assert_empty ids('"الزكاة نسبة"')
  end

  # --- Match modes --------------------------------------------------------
  def test_substring_is_default_and_backward_compatible
    assert_equal %w[T04 T04 T05], ids("rate") # "separate" contains "rate"
    assert_equal ids("rate"), ids("rate", match: :substring)
  end

  def test_whole_word_mode
    assert_equal %w[T04 T04], ids("rate", match: :whole_word)
    assert_equal %w[T04 T04], ids("rate", match: "whole_word")
    assert_empty ids("gol", match: :whole_word)
    assert_equal %w[T02 T03], ids("gol")
  end

  def test_whole_word_arabic_allows_proclitics
    assert_equal %w[T02 T03], ids("ذهب", match: :whole_word)   # matches الذهب
    assert_equal %w[T01], ids("مدخرات", match: :whole_word)     # matches المدخرات
    assert_empty ids("ذه", match: :whole_word)
  end

  def test_whole_word_phrase
    assert_equal %w[T02], ids('"gold bullion"', match: :whole_word)
    assert_empty ids('"old bullion"', match: :whole_word)
  end

  def test_invalid_match_mode
    assert_invalid("gold", match: :fuzzy)
    assert_invalid("gold", match: nil)
    assert_invalid("gold", match: 3)
  end

  def test_regex_metacharacters_are_literal
    %w[.* [a-z] \\d+ ^gold gold$ a|b].each do |q|
      assert_empty ids(q), q
      assert_empty ids(q, match: :whole_word), q
    end
  end

  # --- Filters ------------------------------------------------------------
  def test_category_filter
    assert_equal %w[T02], ids("gold", category: "bullion")
    assert_equal %w[T03], ids("gold", category: "jewelry")
  end

  def test_source_filter
    assert_equal %w[T02], ids("gold", source_id: "S1")
    assert_equal %w[T02 T03], ids("gold", source_id: "S2")
    assert_equal %w[T01 T02], ids("", source_id: "S1")
  end

  def test_policy_filter_selects_exact_versions
    assert_equal [ [ "T01", 1 ], [ "T04", 1 ] ], keys("", policy_id: "P1")
    assert_equal [ [ "T04", 2 ] ], keys("", policy_id: "P2")
    assert_equal [ [ "T04", 2 ] ], keys("revised", policy_id: "P2")
    assert_empty keys("revised", policy_id: "P1")
  end

  def test_combined_filters
    assert_equal %w[T04], ids("rate", category: "rate", source_id: "S2", policy_id: "P1")
    assert_empty ids("gold", category: "cash", source_id: "S1")
  end

  def test_symbol_filters_accepted
    assert_equal ids("gold", category: "bullion", source_id: "S1"), ids("gold", category: :bullion, source_id: :S1)
    assert_equal keys("", policy_id: "P1"), keys("", policy_id: :P1)
  end

  def test_unknown_filters_raise_invalid_filter
    assert_invalid("gold", InvalidFilter, category: "bogus")
    assert_invalid("gold", InvalidFilter, source_id: "bogus")
    assert_invalid("gold", InvalidFilter, policy_id: "bogus")
    assert_invalid("gold", InvalidFilter, category: "")
    assert_invalid("gold", InvalidFilter, source_id: "")
    assert_invalid("gold", InvalidFilter, category: "Bullion") # case-sensitive IDs
  end

  def test_malformed_filter_types
    assert_invalid("gold", InvalidFilter, category: 5)
    assert_invalid("gold", InvalidFilter, source_id: [ "S1" ])
    assert_invalid("gold", InvalidFilter, policy_id: { id: "P1" })
  end

  def test_invalid_filter_is_an_invalid_query
    assert_operator InvalidFilter, :<, Invalid
    e = assert_raises(Invalid) { @search.search(query: "gold", source_id: "bogus") }
    assert_equal "Unknown source", e.message
  end

  def test_filters_validated_even_for_empty_query
    assert_invalid("", InvalidFilter, category: "bogus")
  end

  def test_questionnaire_only_category_is_rejected_not_empty
    refute_includes @search.known_categories, "metal"
    assert_invalid("", InvalidFilter, category: "metal")
  end

  # --- Empty query / empty results ---------------------------------------
  def test_empty_query_returns_all_filtered_records_in_stable_order
    expected = [ [ "T01", 1 ], [ "T02", 1 ], [ "T03", 1 ], [ "T04", 1 ], [ "T04", 2 ], [ "T05", 1 ] ]
    assert_equal expected, keys("")
    assert_equal expected, keys("   \t ")
    assert_equal expected, keys("‏")
    assert_equal %w[T02], ids("", category: "bullion")
  end

  def test_empty_result_is_empty_array
    result = @search.search(query: "zzzzunmatched")
    assert_equal [], result
  end

  # --- Invalid queries ----------------------------------------------------
  def test_non_text_queries
    [ nil, 5, :gold, [ "gold" ], { q: "gold" } ].each { |q| assert_invalid(q) }
  end

  def test_invalid_encodings
    assert_invalid("gold \xFF".dup.force_encoding("UTF-8"))
    assert_invalid("gold \xFF".b)
    assert_equal ids("gold"), ids("gold".b) # ASCII-only binary is accepted
    assert_equal ids("gold"), ids("gold".encode("UTF-16LE"))
  end

  def test_control_characters_rejected
    [ "gold\0", "gold\u0007", "\u001Bgold", "gold\u007F" ].each { |q| assert_invalid(q) }
  end

  def test_terms_that_normalize_to_nothing_are_rejected
    # Regression: in V4 these matched every record.
    [ '"   "', '""', "“”", "ً", "ـ", "gold ّ", "\"َُ\"" ].each { |q| assert_invalid(q) }
  end

  def test_malformed_syntax
    [ "gold AND", "AND gold", "OR gold", "gold OR OR silver", "gold AND AND silver", "NOT", "gold NOT",
     "(gold", "gold)", "()", ")(", "(gold))", "((gold)", '"gold', 'gold"', "“gold", "«gold", "gold”",
     "gold»", "\"gold\nsilver\"", "NOT OR gold", "( AND )" ].each { |q| assert_invalid(q) }
  end

  def test_error_messages_never_echo_query
    secret = "acct-9911-2233 balance 50000"
    [ "\"#{secret}", "(#{secret}", "#{secret}\0", "#{secret} AND" ].each do |q|
      e = assert_raises(Invalid) { @search.search(query: q) }
      refute_includes e.message, "9911"
      refute_includes e.message, "50000"
    end
  end

  # --- Bounds -------------------------------------------------------------
  def test_length_bound
    assert_equal [], ids("x" * 512)
    assert_invalid("x" * 513)
  end

  def test_length_bound_counts_characters_not_bytes
    arabic = "ذ" * 512 # 1024 bytes
    assert_equal [], ids(arabic)
    assert_invalid("ذ" * 513)
  end

  def test_token_bound
    assert_equal [], ids("zz " * 80)
    assert_invalid("zz " * 81)
  end

  def test_operators_and_parentheses_count_as_tokens
    assert_equal %w[T02 T03], ids(("(" * 39) + "gold" + (")" * 39)) # 79 tokens
    assert_invalid(("(" * 40) + "gold" + (")" * 40)) # 81 tokens
    assert_invalid(([ "gold" ] * 41).join(" OR ")) # 81 tokens
  end

  # --- Determinism and read-only behavior --------------------------------
  def test_repeatable_results
    first = keys("gold OR rate OR الذهب")
    50.times { assert_equal first, keys("gold OR rate OR الذهب") }
  end

  def test_order_independent_of_registry_file_order
    reversed = Service.new(registry: SearchFixture.registry(rules: SearchFixture::RULES.reverse))
    assert_equal keys(""), reversed.search(query: "").map { |r| [ r["rule_id"], r["version"] ] }
    assert_equal keys("gold OR rate"), reversed.search(query: "gold OR rate").map { |r| [ r["rule_id"], r["version"] ] }
  end

  def test_results_are_frozen_registry_records
    results = @search.search(query: "gold")
    assert results.all?(&:frozen?)
    assert_same @registry.rule("T02"), results.first
    assert_raises(FrozenError) { results.first["executable"] = true }
  end

  def test_query_string_is_not_mutated
    q = +"gold AND silver"
    @search.search(query: q)
    assert_equal "gold AND silver", q
    assert_equal %w[T02], ids("gold AND silver".freeze)
  end

  def test_parse_is_pure_and_validates
    assert_nil Service.parse("")
    assert_equal [ :term, "الذهب" ], Service.parse("الذَّهَب")
    assert_raises(Invalid) { Service.parse("(gold") }
  end
end

class CheckmateShariaSearchRegistryTest < Minitest::Test
  Invalid = CheckmateSharia::SearchService::InvalidQuery

  def setup
    @registry = CheckmateSharia::Registry.new
    @search = CheckmateSharia::SearchService.new(registry: @registry)
  end

  def ids(query, **opts) = @search.search(query: query, **opts).map { |r| r["rule_id"] }

  def test_registry_baseline_preserved
    assert_equal 19, @registry.rules.size
    assert_equal 85, @registry.questions.size
    assert_equal 2, @registry.policies.size
    assert_empty @registry.active_policies
    assert_equal @registry.rules.map { |r| r["rule_id"] }.sort, ids("").sort
  end

  def test_existing_interface_still_works
    # R02 (hawl) carries the "maintained nisab" keyword, so it is a legitimate candidate.
    assert_equal %w[R01 R02], @search.search(query: "nisab", category: nil, source_id: nil, policy_id: nil).map { |r| r["rule_id"] }
    assert_equal [ "R01" ], ids("nisab AND threshold", category: "nisab")
    assert_equal [ "R01" ], ids("nisab", category: "nisab", source_id: "ZC", policy_id: "cash_endpoint_v1")
    assert_kind_of CheckmateSharia::SearchService, CheckmateSharia::SearchService.new
  end

  def test_sample_retrievals
    assert_equal %w[R01 R09 R10], ids("gold")
    assert_equal ids("gold"), ids("الذهب")
    assert_equal %w[R05], ids("rate", match: :whole_word)
    assert_includes ids("rate"), "R19" # substring default: "separate"
    assert_equal %w[R01], ids("٨٥")
  end

  def test_draft_policy_filter_is_membership_only
    assert_equal %w[R01 R02 R03 R04 R05 R06 R07 R08], ids("", policy_id: "cash_endpoint_v1")
    assert_empty @registry.active_policies
    assert_raises(CheckmateSharia::Registry::InactivePolicy) { @registry.active_policy!("cash_endpoint_v1") }
  end

  def test_results_never_authorize
    results = @search.search(query: "", policy_id: "cash_endpoint_v1")
    assert results.none? { |r| r["executable"] }
    assert results.none? { |r| r.key?("applied_eligible") }
    assert results.all? { |r| r["review_status"] == "draft" }
  end

  def test_guided_preference_is_not_a_policy_filter
    assert_raises(CheckmateSharia::SearchService::InvalidFilter) { ids("", policy_id: "guided") }
  end

  def test_questionnaire_only_categories_fail_closed
    %w[metal loan credit_card general].each do |cat|
      refute_includes @search.known_categories, cat
      assert_raises(CheckmateSharia::SearchService::InvalidFilter, cat) { ids("", category: cat) }
    end
    assert_equal @registry.rule_categories.sort, @search.known_categories
  end

  def test_injection_like_input_is_plain_text
    assert_empty ids("' OR 1=1 --")
    assert_empty ids('"; DROP TABLE rules; --"')
    assert_empty ids('#{system("id")}')
  end

  def test_every_rule_is_retrievable_by_its_id
    @registry.rules.each do |r|
      assert_includes ids(r["rule_id"], match: :whole_word), r["rule_id"]
    end
  end

  def test_every_arabic_keyword_round_trips
    @registry.rules.each do |r|
      r.fetch("keywords_ar", []).each { |kw| assert_includes ids("\"#{kw}\""), r["rule_id"], kw }
    end
  end
end
