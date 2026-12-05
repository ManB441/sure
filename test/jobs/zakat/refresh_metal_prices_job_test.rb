require "test_helper"
require_relative "../../support/zakat_metal_prices_helper"

class Zakat::RefreshMetalPricesJobTest < ActiveJob::TestCase
  include ZakatMetalPricesHelper
  setup { setup_metal_prices }
  teardown { cleanup_metal_prices }

  test "refreshes silver even if gold fails and deduplicates a repeated job" do
    Zakat::MetalPriceService.stubs(:new).returns(@metal_service)
    gold = stub_request(:get, "https://api.gold-api.com/price/XAU").to_return(status: 400)
    silver = stub_metal("XAG")
    2.times { Zakat::RefreshMetalPricesJob.perform_now }
    assert_requested gold, times: 1
    assert_requested silver, times: 1
    assert @metal_service.call("XAG").usable?
    assert_not @metal_service.call("XAU").usable?
  end

  test "scheduler registers a valid ActiveJob schedule with a five-minute default" do
    Sidekiq::Cron::Job.expects(:create).with do |attributes|
      assert_equal "*/5 * * * *", attributes[:cron]
      assert_equal "Zakat::RefreshMetalPricesJob", attributes[:class]
      assert attributes[:active_job]
      assert_equal "scheduled", attributes[:queue]
      assert Fugit.parse_cron(attributes[:cron])
    end.returns(true)
    ZakatMetalPriceScheduler.sync!
  end
  test "nonstandard intervals retain a valid cron and use the shared cooldown" do
    config = Rails.configuration.x.zakat_metal_prices
    original = config.refresh_interval
    config.refresh_interval = 420
    Sidekiq::Cron::Job.expects(:create).with do |attributes|
      assert_equal "*/30 * * * * *", attributes[:cron]
      assert Fugit.parse_cron(attributes[:cron])
    end.returns(true)
    ZakatMetalPriceScheduler.sync!
  ensure
    config.refresh_interval = original
  end
end
