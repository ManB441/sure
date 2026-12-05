require "test_helper"
require_relative "../../support/zakat_metal_prices_helper"

class Zakat::MetalPriceServiceTest < ActiveSupport::TestCase
  include ZakatMetalPricesHelper
  setup { setup_metal_prices }
  teardown { cleanup_metal_prices }

  test "validates API quotes and converts troy ounces with exact decimals" do
    stub_metal
    result = @metal_service.refresh("XAU")
    assert result.usable?
    assert_equal :live, result.status
    assert_equal "USD", result.currency
    assert_equal "Gold API", result.source
    assert_equal "XAU", result.symbol
    assert_equal BigDecimal("3110.34768"), result.price_per_troy_ounce
    assert_equal BigDecimal("100"), result.price_per_gram
    assert_equal 60, result.age_seconds
    assert_equal 1.minute.ago, result.timestamp
    assert_equal "troy_ounce", result.unit
  end

  test "reads are shared between service instances and never perform HTTP" do
    stub_metal
    @metal_service.refresh("XAU")
    other = Zakat::MetalPriceService.new(store: @metal_store)
    assert_equal :cached, other.call("XAU").status
    assert_equal BigDecimal("100"), other.call("XAU").price_per_gram
    assert_requested :get, "https://api.gold-api.com/price/XAU", times: 1
  end

  test "temporary failures retry at one and two seconds plus bounded jitter" do
    request = stub_request(:get, "https://api.gold-api.com/price/XAU")
      .to_return(status: 503).then.to_return(status: 502).then.to_return(status: 200, body: metal_payload)
    assert_equal :live, @metal_service.refresh("XAU").status
    assert_requested request, times: 3
    assert @delays[0].between?(1, 1.25)
    assert @delays[1].between?(2, 2.5)
  end

  test "timeouts stop after three attempts and return a structured error" do
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_timeout
    result = @metal_service.refresh("XAU")
    assert_not result.usable?
    assert_nil result.price_per_gram
    assert_equal "network_error", result.error[:code]
    assert_equal Zakat::MetalPriceService::UNAVAILABLE_MESSAGE, result.error[:message]
    assert_requested request, times: 3
    assert_equal 2, @delays.size
  end

  test "permanent client errors do not retry" do
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 401)
    assert_equal :unavailable, @metal_service.refresh("XAU").status
    assert_requested request, times: 1
    assert_empty @delays
  end

  test "rate limits defer all callers until Retry-After rather than sleeping a worker" do
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 429, headers: { "Retry-After" => "600" })
    @metal_service.refresh("XAU")
    travel 599.seconds
    @metal_service.refresh("XAU")
    assert_requested request, times: 1
    assert_empty @delays
    travel 1.second
    @metal_service.refresh("XAU")
    assert_requested request, times: 2
  end

  test "HTTP-date Retry-After is respected and the other metal can still refresh" do
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 503, headers: { "Retry-After" => 5.minutes.from_now.httpdate })
    @metal_service.refresh("XAU")
    stub_metal("XAG")
    assert_equal :live, @metal_service.refresh("XAG").status
    travel 4.minutes
    @metal_service.refresh("XAU")
    assert_requested request, times: 1
  end

  test "repeated jobs inside the refresh interval issue only one request" do
    request = stub_metal
    2.times { @metal_service.refresh("XAU") }
    travel 299.seconds
    @metal_service.refresh("XAU")
    assert_requested request, times: 1
    travel 1.second
    @metal_service.refresh("XAU")
    assert_requested request, times: 2
  end

  test "request duration does not make the next five-minute cron tick skip a refresh" do
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return do
      travel 2.seconds
      { status: 200, body: metal_payload }
    end
    @metal_service.refresh("XAU")
    travel_to Time.utc(2026, 12, 5, 12, 5, 0)
    assert_equal :live, @metal_service.refresh("XAU").status
    assert_requested request, times: 2
  end

  test "cached data is usable at 2h59m but not exactly three hours and reads never renew it" do
    timestamp = 2.hours.ago - 59.minutes
    stub_metal(updatedAt: timestamp.iso8601)
    @metal_service.refresh("XAU")
    result = @metal_service.call("XAU")
    assert result.usable?
    assert_equal timestamp, result.timestamp
    travel 59.seconds
    assert @metal_service.call("XAU").usable?
    travel 1.second
    expired = @metal_service.call("XAU")
    assert_not expired.usable?
    assert_nil expired.price_per_troy_ounce
    assert_equal "expired", expired.error[:code]
  end

  test "source age rather than fetch time controls freshness including weekends" do
    assert Date.current.saturday?
    stub_metal(updatedAt: 3.hours.ago.iso8601)
    result = @metal_service.refresh("XAU")
    assert_not result.usable?
    assert_nil result.price_per_gram
  end

  test "missing prices do not produce zero or invented prices" do
    result = @metal_service.call("XAG")
    assert_equal :unavailable, result.status
    assert_nil result.timestamp
    assert_nil result.price_per_gram
    assert_equal "missing", result.error[:code]
  end

  test "failed refresh preserves a usable cached price and its original timestamp" do
    stub_metal
    old = @metal_service.refresh("XAU")
    travel 5.minutes
    stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 503)
    result = @metal_service.refresh("XAU")
    assert_equal :cached, result.status
    assert_equal old.timestamp, result.timestamp
    assert_equal old.price_per_gram, result.price_per_gram
    assert_equal 360, result.age_seconds
  end

  test "exhausted retries may use a 2h59m cached price but never one exactly 3h old" do
    timestamp = 2.hours.ago - 54.minutes
    stub_metal(updatedAt: timestamp.iso8601)
    @metal_service.refresh("XAU")
    travel 5.minutes
    WebMock.reset!
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 503)
    result = @metal_service.refresh("XAU")
    assert_equal :cached, result.status
    assert_equal timestamp, result.timestamp
    assert_requested request, times: 3
    travel 1.minute
    assert_equal :unavailable, @metal_service.refresh("XAU").status
    assert_requested request, times: 6
  end

  test "each request is bounded by the configured total timeout" do
    @metal_config.request_timeout = 0.02
    @metal_config.max_attempts = 1
    stub_request(:get, "https://api.gold-api.com/price/XAU").to_return do
      sleep 1
      { status: 200, body: metal_payload }
    end
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_not @metal_service.refresh("XAU").usable?
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.8
  end

  test "request timeout and attempt count are configurable" do
    @metal_config.request_timeout = 2
    @metal_config.max_attempts = 2
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_timeout
    connection = Faraday.new(url: Zakat::MetalPriceService::BASE_URL)
    Faraday.expects(:new).with(url: Zakat::MetalPriceService::BASE_URL, request: { timeout: 2, open_timeout: 2 }).twice.returns(connection)
    assert_not @metal_service.refresh("XAU").usable?
    assert_requested request, times: 2
    assert_equal 1, @delays.size
  end

  test "an older response cannot replace a newer quote" do
    stub_metal
    original = @metal_service.refresh("XAU")
    travel 5.minutes
    stub_metal(price: 9999, updatedAt: (original.timestamp - 1.second).iso8601)
    result = @metal_service.refresh("XAU")
    assert_equal :cached, result.status
    assert_equal original.timestamp, result.timestamp
    assert_equal original.price_per_gram, result.price_per_gram
  end

  test "equally recent responses may replace a cached quote" do
    stub_metal
    original = @metal_service.refresh("XAU")
    travel 5.minutes
    stub_metal(price: 6220.69536, updatedAt: original.timestamp.iso8601)
    assert_equal BigDecimal("200"), @metal_service.refresh("XAU").price_per_gram
  end

  {
    wrong_symbol: { symbol: "XAG" }, wrong_currency: { currency: "EUR" }, wrong_unit: { unit: "ounce" },
    zero: { price: 0 }, negative: { price: -1 }, missing_price: { price: nil }, string_price: { price: "100" },
    missing_timestamp: { updatedAt: nil }, invalid_timestamp: { updatedAt: "yesterday" },
    unzoned_timestamp: { updatedAt: "2026-12-05T11:59:00" }, future_timestamp: { updatedAt: "2026-12-05T12:05:01Z" },
    exactly_three_hours: { updatedAt: "2026-12-05T09:00:00Z" }, expired: { updatedAt: "2026-12-04T12:00:00Z" }
  }.each do |label, payload|
    test "rejects #{label} without destroying valid cached data" do
      stub_metal
      old = @metal_service.refresh("XAU")
      travel 5.minutes
      stub_metal(**payload)
      result = @metal_service.refresh("XAU")
      assert_equal :cached, result.status
      assert_equal old.timestamp, result.timestamp
      assert_equal old.price_per_gram, result.price_per_gram
    end
  end

  [ "not json", "[]", '{"price":NaN}', '{"price":Infinity}' ].each_with_index do |body, index|
    test "rejects invalid JSON or non-object body #{index}" do
      request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 200, body: body)
      assert_not @metal_service.refresh("XAU").usable?
      assert_requested request, times: 1
    end
  end

  test "gold and silver fail independently" do
    stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 400)
    stub_metal("XAG")
    assert_not @metal_service.refresh("XAU").usable?
    assert @metal_service.refresh("XAG").usable?
  end

  test "manual prices require positive finite amounts and explicit currency and unit" do
    [ "0", "-1", "NaN", "Infinity", "abc", "" ].each do |amount|
      assert_not @metal_service.manual("XAU", price: amount, currency: "USD", unit: "gram").usable?
    end
    assert_not @metal_service.manual("XAU", price: "1", currency: "XYZ", unit: "gram").usable?
    assert_not @metal_service.manual("XAU", price: "1", currency: "", unit: "gram").usable?
    assert_not @metal_service.manual("XAU", price: "1", currency: "USD", unit: "").usable?
    manual = @metal_service.manual("XAU", price: "100", currency: "ILS", unit: "gram")
    assert_equal :manual, manual.status
    assert_equal "User-provided", manual.source
    assert_equal BigDecimal("3110.34768"), manual.price_per_troy_ounce
    assert_equal "ILS", manual.currency
    assert_not @metal_service.call("XAU").usable?
  end

  test "concurrent refreshes across service instances make one API request" do
    entered = Queue.new
    release = Queue.new
    request = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return do
      entered << true
      release.pop
      { status: 200, body: metal_payload }
    end
    worker = Thread.new { @metal_service.refresh("XAU") }
    begin
      Timeout.timeout(5) { entered.pop }
      other = Zakat::MetalPriceService.new(store: @metal_store)
      assert_equal :unavailable, other.refresh("XAU").status
    ensure
      release << true
      worker.join
    end
    assert worker.value.usable?
    assert_requested request, times: 1
  end

  test "a worker whose lease was replaced cannot write or release the newer lock" do
    @metal_store.with_lock("XAU") do |token|
      Sidekiq.redis { |redis| redis.call("SET", "#{@metal_prefix}:XAU:lock", "successor", "EX", 30) }
      assert_not @metal_store.write("XAU", { "quote" => {} }, token: token)
    end
    assert_equal "successor", Sidekiq.redis { |redis| redis.call("GET", "#{@metal_prefix}:XAU:lock") }
  end
end
