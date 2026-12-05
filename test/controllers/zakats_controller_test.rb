require "test_helper"
require_relative "../support/zakat_metal_prices_helper"

class ZakatsControllerTest < ActionDispatch::IntegrationTest
  include ZakatMetalPricesHelper

  setup do
    setup_metal_prices
    Zakat::MetalPriceService.stubs(:new).returns(@metal_service)
    sign_in users(:empty)
    users(:empty).family.update!(currency: "USD")
  end
  teardown { cleanup_metal_prices }

  test "report renders independent prices with source timestamp and currency" do
    refresh_metals
    get zakat_path(step: "report", scope: "family")
    assert_response :success
    assert_select "[data-metal='XAU'][data-nisab-status='cached']" do
      assert_select "dd", text: /\$3,110\.35 USD per troy ounce/
      assert_select "dd", text: /\$100\.00 USD per gram/
      assert_select "p", text: "Source: Gold API"
      assert_select "p", text: /Price timestamp:/
    end
    assert_select "form[action='#{manual_price_zakat_path}']", count: 2
  end

  test "missing prices block dependent calculations and display exact recovery message" do
    get zakat_path(step: "result", scope: "family")
    assert_response :success
    assert_select "[data-nisab-status='unavailable'] p", text: Zakat::MetalPriceService::UNAVAILABLE_MESSAGE, count: 2
    assert_select "form[action='#{complete_zakat_path}']", count: 0
    assert_select "h2", text: I18n.t("zakats.show.report.heading")
    assert_no_difference "Zakat::Assessment.count" do
      post complete_zakat_path, params: { scope: "family" }
    end
  end

  test "silver selection proceeds when gold is unavailable" do
    stub_metal("XAG")
    @metal_service.refresh("XAG")
    get zakat_path(step: "result", scope: "family", nisab: "silver")
    assert_response :success
    assert_select "h2", text: I18n.t("zakats.show.result.heading")
    assert_select "form[action='#{complete_zakat_path}']", count: 1
    assert_select "a[href=?]", zakat_path(step: "report", scope: "family", nisab: "silver")
    get zakat_path(step: "result", scope: "family", nisab: "gold")
    assert_select "h2", text: I18n.t("zakats.show.report.heading")
  end

  test "manual form stores a private price with explicit currency and unit" do
    post manual_price_zakat_path, params: { scope: "family", metal: "XAU", manual_price: { price: "100", currency: "USD", unit: "gram" } }
    assert_redirected_to zakat_path(step: "report", scope: "family", nisab: "gold")
    get zakat_path(step: "result", scope: "family")
    assert_select "[data-metal='XAU'][data-nisab-status='manual']" do
      assert_select "p", text: "Source: User-provided"
    end
    assert_not @metal_service.call("XAU").usable?
  end

  test "invalid manual prices and caller supplied timestamps are not accepted" do
    post manual_price_zakat_path, params: { metal: "XAU", manual_price: { price: "-1", currency: "USD", unit: "gram" } }
    assert_not Zakat::CalculationSession.new(user: users(:empty), session: Current.session, service: @metal_service).prices["gold"].usable?
    post manual_price_zakat_path, params: { metal: "XAU", manual_price: { price: "100", currency: "USD", unit: "gram", timestamp: "2020-01-01T00:00:00Z" } }
    get zakat_path(step: "result", scope: "family")
    assert_select "[data-nisab-status='manual']", count: 1
  end

  test "retry queues background refresh without making API requests in the web process" do
    assert_enqueued_with(job: Zakat::RefreshMetalPricesJob) { post refresh_prices_zakat_path, params: { scope: "family" } }
    assert_not_requested :get, /api.gold-api.com/
    assert_redirected_to zakat_path(step: "report", scope: "family", nisab: "gold")
  end

  test "manual values are isolated between users and separate sign-in sessions" do
    post manual_price_zakat_path, params: { metal: "XAU", manual_price: { price: "100", currency: "USD", unit: "gram" } }
    sign_in users(:family_member)
    get zakat_path(step: "report", scope: "family")
    assert_select "[data-nisab-status='manual']", count: 0
    sign_in users(:empty)
    get zakat_path(step: "report", scope: "family")
    assert_select "[data-nisab-status='manual']", count: 0
  end

  test "manual values expire exactly at three hours and a new calculation clears them" do
    post manual_price_zakat_path, params: { metal: "XAU", manual_price: { price: "100", currency: "USD", unit: "gram" } }
    travel 3.hours
    get zakat_path(step: "report", scope: "family")
    assert_select "[data-nisab-status='manual']", count: 0
    post manual_price_zakat_path, params: { metal: "XAU", manual_price: { price: "100", currency: "USD", unit: "gram" } }
    post reset_prices_zakat_path
    get zakat_path(step: "report", scope: "family")
    assert_select "[data-nisab-status='manual']", count: 0
  end

  test "completion persists exact input prices and converted thresholds" do
    refresh_metals
    users(:empty).family.update!(currency: "ILS")
    ExchangeRate.create!(from_currency: "USD", to_currency: "ILS", rate: BigDecimal("3.5"), date: Date.current)
    assert_difference "Zakat::Assessment.count", 1 do
      post complete_zakat_path, params: { scope: "family", nisab: "gold" }
    end
    assessment = users(:empty).zakat_assessments.last
    assert_equal users(:empty).family, assessment.family
    assert_equal "3110.34768", assessment.snapshot.dig("metal_prices", "gold", "price_per_troy_ounce")
    assert_equal "USD", assessment.snapshot.dig("metal_prices", "gold", "currency")
    assert_equal "Gold API", assessment.snapshot.dig("metal_prices", "gold", "source")
    assert_equal "2026-12-05T11:59:00.000000Z", assessment.snapshot.dig("metal_prices", "gold", "timestamp")
    assert_equal "29750.0", assessment.snapshot.dig("thresholds", "gold")
    assert_not assessment.update(snapshot: { changed: true })
    assert_empty users(:family_member).zakat_assessments
  end

  test "manual prices retain their provenance in the audit snapshot" do
    post manual_price_zakat_path, params: { metal: "XAU", manual_price: { price: "100", currency: "USD", unit: "gram" } }
    post complete_zakat_path
    snapshot = users(:empty).zakat_assessments.last.snapshot
    assert_equal "manual", snapshot.dig("metal_prices", "gold", "status")
    assert_equal "User-provided", snapshot.dig("metal_prices", "gold", "source")
  end

  test "editing live rates or prices cannot change a saved assessment" do
    refresh_metals
    post complete_zakat_path, params: { scope: "family" }
    assessment = users(:empty).zakat_assessments.last
    original = assessment.snapshot.deep_dup
    post manual_price_zakat_path, params: { metal: "XAU", manual_price: { price: "200", currency: "USD", unit: "gram" } }
    assert_equal original, assessment.reload.snapshot
    assert_equal BigDecimal("100"), @metal_service.call("XAU").price_per_gram
  end

  test "currency conversion failure affects only that metal" do
    refresh_metals
    users(:empty).family.update!(currency: "ILS")
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)
    post manual_price_zakat_path, params: { metal: "XAG", manual_price: { price: "1", currency: "ILS", unit: "gram" } }
    get zakat_path(step: "result", scope: "family", nisab: "silver")
    assert_select "h2", text: I18n.t("zakats.show.result.heading")
    assert_select "p", text: I18n.t("zakats.nisab_prices.conversion_unavailable", from: "USD", to: "ILS")
  end
end
