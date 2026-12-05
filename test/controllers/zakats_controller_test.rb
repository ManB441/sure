require "test_helper"

class ZakatsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    travel_to Time.utc(2026, 12, 5, 12, 0, 0)
    users(:family_admin).family.update!(currency: "USD")
  end

  teardown do
    Rails.cache = @original_cache
  end

  test "shows live Gold API prices with currency, source and update time" do
    stub_gold_api

    get zakat_path(step: "report", scope: "family")

    assert_response :success
    assert_select "[data-testid='nisab-prices'][data-nisab-status='live']" do
      assert_select "p", text: /#{I18n.t("zakats.nisab_prices.status.live")}/
      assert_select "dd", text: /\$3,110\.35 USD per troy ounce/
      assert_select "dd", text: /\$100\.00 USD per gram/
      assert_select "a[href='https://gold-api.com']", text: "Gold API"
      assert_select "p", text: /Last updated by the source:/
    end
  end

  test "labels last confirmed prices as stale after a failed refresh" do
    stub_gold_api
    get zakat_path(step: "report", scope: "family")

    travel 1.minute
    WebMock.reset!
    stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 502)
    get zakat_path(step: "report", scope: "family")

    assert_select "[data-nisab-status='stale']" do
      assert_select "p", text: /#{I18n.t("zakats.nisab_prices.status.stale")}/
      assert_select "p", text: I18n.t("zakats.nisab_prices.stale_explanation")
    end
  end

  test "shows prices as unavailable and blocks the result step when Gold API fails" do
    stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 500)

    get zakat_path(step: "result", scope: "family")

    assert_response :success
    assert_select "[data-nisab-status='unavailable']" do
      assert_select "p", text: I18n.t("zakats.nisab_prices.unavailable_explanation")
    end
    assert_select "dd", text: /per troy ounce/, count: 0
    assert_select "h2", text: I18n.t("zakats.show.report.heading")
  end

  test "explains USD to family-currency conversion for an ILS family" do
    # The dylan_family fixtures include accounts that need user answers, which
    # deliberately blocks the result step. Use the empty family so this test
    # exercises the converted thresholds rather than that guard.
    sign_in users(:empty)
    users(:empty).family.update!(currency: "ILS")
    ExchangeRate.create!(from_currency: "USD", to_currency: "ILS", rate: BigDecimal("3.5"), date: Date.new(2026, 12, 5))
    stub_gold_api

    get zakat_path(step: "result", scope: "family")

    assert_select "[data-nisab-status='live']" do
      assert_select "p", text: I18n.t("zakats.nisab_prices.converted", from: "USD", to: "ILS")
    end
    assert_select "span", text: /29,750\.00/
  end

  test "says the Nisab cannot be calculated when no USD to ILS rate exists" do
    users(:family_admin).family.update!(currency: "ILS")
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)
    stub_gold_api

    get zakat_path(step: "report", scope: "family")

    assert_select "p", text: I18n.t("zakats.nisab_prices.conversion_unavailable", from: "USD", to: "ILS")
  end

  private
    def stub_gold_api
      { "XAU" => 3110.34768, "XAG" => 31.1034768 }.each do |symbol, price|
        stub_request(:get, "https://api.gold-api.com/price/#{symbol}").to_return(
          status: 200, headers: { "Content-Type" => "application/json" },
          body: { currency: "USD", price: price, symbol: symbol, updatedAt: "2026-12-05T11:59:00Z" }.to_json
        )
      end
    end
end
