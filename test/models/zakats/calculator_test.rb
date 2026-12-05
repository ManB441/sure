require "test_helper"

class Zakats::CalculatorTest < ActiveSupport::TestCase
  setup do
    @family = families(:empty)
    @family.update!(currency: "USD")
    travel_to Time.utc(2026, 12, 5, 12, 0, 0)
  end

  test "derives Nisab thresholds from per-gram prices and the 85 g / 595 g weights" do
    stub_prices(live_prices)

    result = calculate

    assert_equal BigDecimal("8500"), result.nisab_thresholds["gold"]
    assert_equal BigDecimal("595"), result.nisab_thresholds["silver"]
    assert_equal "USD", result.currency
  end

  test "converts USD prices to the family currency with Sure's exchange rates" do
    @family.update!(currency: "ILS")
    ExchangeRate.create!(from_currency: "USD", to_currency: "ILS", rate: BigDecimal("3.5"), date: Date.new(2026, 12, 5))
    stub_prices(live_prices)

    result = calculate

    assert_equal BigDecimal("29750"), result.nisab_thresholds["gold"]
    assert_equal BigDecimal("2082.5"), result.nisab_thresholds["silver"]
    assert_equal "ILS", result.currency
  end

  test "leaves the Nisab unresolved when no USD to family-currency rate exists" do
    @family.update!(currency: "ILS")
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)
    stub_prices(live_prices)

    result = calculate

    assert_nil result.nisab_thresholds["gold"]
    assert_nil result.nisab_thresholds["silver"]
    assert result.unresolved
    assert_not result.above_nisab
    assert_equal BigDecimal("0"), result.zakat_due
  end

  test "does not calculate with any default prices when prices are unavailable" do
    stub_prices(Zakats::NisabPrices::Result.new(status: :unavailable, currency: nil, gold_price_per_ounce: nil,
                                                silver_price_per_ounce: nil, gold_updated_at: nil,
                                                silver_updated_at: nil, fetched_at: nil, error: :request_failed))

    result = calculate

    assert_equal({ "gold" => nil, "silver" => nil }, result.nisab_thresholds)
    assert result.unresolved
    assert_equal BigDecimal("0"), result.zakat_due
  end

  test "still calculates with stale prices, which the view labels as stale" do
    stub_prices(live_prices.with(status: :stale))

    result = calculate

    assert_equal BigDecimal("8500"), result.nisab_thresholds["gold"]
    assert_equal :stale, result.nisab_prices.status
  end

  test "passes the family to the price service for diagnostics" do
    Zakats::NisabPrices.expects(:new).with(family: @family).returns(stub(call: live_prices))

    calculate
  end

  private
    def calculate(nisab_choice: "gold")
      Zakats::Calculator.new(accounts: [], family: @family, scope: "family", profile: nil,
                             answers: {}, nisab_choice: nisab_choice).call
    end

    def stub_prices(result)
      Zakats::NisabPrices.any_instance.stubs(:call).returns(result)
    end

    def live_prices
      updated_at = Time.utc(2026, 12, 5, 11, 59, 0)
      Zakats::NisabPrices::Result.new(status: :live, currency: "USD",
                                      gold_price_per_ounce: BigDecimal("3110.34768"),
                                      silver_price_per_ounce: BigDecimal("31.1034768"),
                                      gold_updated_at: updated_at, silver_updated_at: updated_at,
                                      fetched_at: updated_at, error: nil)
    end
end
