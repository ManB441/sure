module ZakatMetalPricesHelper
  def setup_metal_prices
    travel_to Time.utc(2026, 12, 5, 12)
    @metal_prefix = "test:zakat:#{SecureRandom.hex(8)}"
    @metal_store = Zakat::MetalPriceStore.new(prefix: @metal_prefix, lease: 30)
    @metal_config = Rails.configuration.x.zakat_metal_prices.dup
    @delays = []
    @metal_service = Zakat::MetalPriceService.new(store: @metal_store, config: @metal_config, sleeper: ->(delay) { @delays << delay })
  end

  def cleanup_metal_prices
    keys = %w[XAU XAG].flat_map { |symbol| [ "#{@metal_prefix}:#{symbol}", "#{@metal_prefix}:#{symbol}:lock" ] }
    Sidekiq.redis { |redis| redis.call("DEL", *keys) }
  end

  def metal_payload(symbol = "XAU", **overrides)
    { currency: "USD", symbol: symbol, price: symbol == "XAU" ? 3110.34768 : 31.1034768,
      updatedAt: 1.minute.ago.iso8601 }.merge(overrides).to_json
  end

  def stub_metal(symbol = "XAU", **overrides)
    stub_request(:get, "https://api.gold-api.com/price/#{symbol}").to_return(status: 200, body: metal_payload(symbol, **overrides))
  end

  def refresh_metals
    %w[XAU XAG].each do |symbol|
      stub_metal(symbol)
      @metal_service.refresh(symbol)
    end
  end
end
