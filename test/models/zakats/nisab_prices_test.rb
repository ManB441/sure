require "test_helper"

class Zakats::NisabPricesTest < ActiveSupport::TestCase
  GOLD_URL = "https://api.gold-api.com/price/XAU".freeze
  SILVER_URL = "https://api.gold-api.com/price/XAG".freeze

  setup do
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    travel_to Time.utc(2026, 12, 5, 12, 0, 0)
  end

  teardown do
    Rails.cache = @original_cache
  end

  test "returns live prices with per-gram conversion" do
    stub_quotes

    result = Zakats::NisabPrices.new.call

    assert_equal :live, result.status
    assert result.available?
    assert_equal "USD", result.currency
    assert_equal BigDecimal("3110.34768"), result.gold_price_per_ounce
    assert_equal BigDecimal("31.1034768"), result.silver_price_per_ounce
    assert_equal BigDecimal("100"), result.gold_price_per_gram
    assert_equal BigDecimal("1"), result.silver_price_per_gram
    assert_equal Time.utc(2026, 12, 5, 11, 59, 0), result.gold_updated_at
    assert_equal Time.utc(2026, 12, 5, 11, 58, 0), result.updated_at
    assert_equal "Gold API", result.source_name
  end

  test "caches successful prices for 30 seconds" do
    stub_quotes

    Zakats::NisabPrices.new.call
    travel 29.seconds
    assert_equal :live, Zakats::NisabPrices.new.call.status
    assert_requested :get, GOLD_URL, times: 1
    assert_requested :get, SILVER_URL, times: 1

    travel 2.seconds
    Zakats::NisabPrices.new.call
    assert_requested :get, GOLD_URL, times: 2
    assert_requested :get, SILVER_URL, times: 2
  end

  test "is unavailable without fallback prices when the API fails and nothing was cached" do
    stub_request(:get, GOLD_URL).to_return(status: 503, body: "unavailable")
    stub_quote(SILVER_URL, quote("XAG", 31.1034768))

    result = Zakats::NisabPrices.new.call

    assert_equal :unavailable, result.status
    assert_not result.available?
    assert_nil result.gold_price_per_ounce
    assert_nil result.silver_price_per_ounce
    assert_nil result.currency
    assert_equal :invalid_response, result.error
  end

  test "reports the last confirmed prices as stale when a later fetch fails" do
    stub_quotes
    Zakats::NisabPrices.new.call

    travel 1.minute
    WebMock.reset!
    stub_request(:get, GOLD_URL).to_timeout

    result = Zakats::NisabPrices.new.call

    assert_equal :stale, result.status
    assert_equal BigDecimal("3110.34768"), result.gold_price_per_ounce
    assert_equal Time.utc(2026, 12, 5, 11, 58, 0), result.updated_at
    assert_equal :request_failed, result.error
  end

  test "backs off for 30 seconds after a failure" do
    stub_request(:get, GOLD_URL).to_return(status: 500)

    Zakats::NisabPrices.new.call
    Zakats::NisabPrices.new.call
    assert_requested :get, GOLD_URL, times: 1

    travel 31.seconds
    Zakats::NisabPrices.new.call
    assert_requested :get, GOLD_URL, times: 2
  end

  test "records a debug log entry on failure" do
    stub_request(:get, GOLD_URL).to_return(status: 500)

    assert_difference -> { DebugLogEntry.where(category: "zakat_nisab_prices", provider_key: "gold_api").count }, 1 do
      Zakats::NisabPrices.new(family: families(:dylan_family)).call
    end
  end

  test "drops last confirmed prices older than 24 hours" do
    stub_quotes
    Zakats::NisabPrices.new.call

    travel 25.hours
    WebMock.reset!
    stub_request(:get, GOLD_URL).to_return(status: 500)

    assert_equal :unavailable, Zakats::NisabPrices.new.call.status
  end

  test "marks prices stale when the source has not updated recently" do
    stub_quote(GOLD_URL, quote("XAU", 3110.34768, updated_at: "2026-12-05T11:00:00Z"))
    stub_quote(SILVER_URL, quote("XAG", 31.1034768))

    result = Zakats::NisabPrices.new.call

    assert_equal :stale, result.status
    assert_nil result.error
  end

  {
    "wrong symbol" => { "symbol" => "XAG" },
    "wrong currency" => { "currency" => "ILS" },
    "string price" => { "price" => "3110.34" },
    "zero price" => { "price" => 0 },
    "negative price" => { "price" => -1 },
    "missing price" => { "price" => nil },
    "missing updatedAt" => { "updatedAt" => nil },
    "malformed updatedAt" => { "updatedAt" => "yesterday" },
    "future updatedAt" => { "updatedAt" => "2026-12-05T13:00:00Z" },
    "updatedAt older than 24 hours" => { "updatedAt" => "2026-12-04T11:00:00Z" }
  }.each do |description, overrides|
    test "rejects a response with #{description}" do
      stub_quote(GOLD_URL, quote("XAU", 3110.34768).merge(overrides))
      stub_quote(SILVER_URL, quote("XAG", 31.1034768))

      result = Zakats::NisabPrices.new.call

      assert_equal :unavailable, result.status
      assert_equal :invalid_response, result.error
    end
  end

  test "rejects non-JSON and non-object bodies" do
    stub_request(:get, GOLD_URL).to_return(status: 200, body: "<html>oops</html>")
    assert_equal :unavailable, Zakats::NisabPrices.new.call.status

    Rails.cache.clear
    stub_request(:get, GOLD_URL).to_return(status: 200, body: "[]")
    assert_equal :unavailable, Zakats::NisabPrices.new.call.status
  end

  private
    def stub_quotes
      stub_quote(GOLD_URL, quote("XAU", 3110.34768, updated_at: "2026-12-05T11:59:00Z"))
      stub_quote(SILVER_URL, quote("XAG", 31.1034768, updated_at: "2026-12-05T11:58:00Z"))
    end

    def stub_quote(url, body)
      stub_request(:get, url).to_return(status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" })
    end

    def quote(symbol, price, updated_at: "2026-12-05T11:59:30Z")
      { "currency" => "USD", "currencySymbol" => "$", "exchangeRate" => 1.0, "name" => symbol, "price" => price,
        "symbol" => symbol, "updatedAt" => updated_at, "updatedAtReadable" => "a few seconds ago" }
    end
end
