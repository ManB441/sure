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
    unavailable = Zakat::MetalPriceService.new.manual("XAU", price: "0", currency: "USD", unit: "gram")
    stub_prices({ "gold" => unavailable, "silver" => unavailable })

    result = calculate

    assert_equal({ "gold" => nil, "silver" => nil }, result.nisab_thresholds)
    assert result.unresolved
    assert_equal BigDecimal("0"), result.zakat_due
  end

  test "one unavailable metal does not block a calculation using the other" do
    prices = live_prices
    prices["gold"] = Zakat::MetalPriceService.new.manual("XAU", price: "0", currency: "USD", unit: "gram")
    stub_prices(prices)
    assert_not calculate(nisab_choice: "silver").unresolved
    assert calculate(nisab_choice: "gold").unresolved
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
      service = Zakat::MetalPriceService.new
      { "gold" => service.manual("XAU", price: "100", currency: "USD", unit: "gram"),
        "silver" => service.manual("XAG", price: "1", currency: "USD", unit: "gram") }
    end
end
