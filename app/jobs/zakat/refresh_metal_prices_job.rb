class Zakat::RefreshMetalPricesJob < ApplicationJob
  queue_as :scheduled

  # HTTP retries are bounded inside MetalPriceService, not multiplied by ActiveJob.
  discard_on RedisClient::Error

  def perform
    service = Zakat::MetalPriceService.new
    Zakat::MetalPriceService::SYMBOLS.each { |symbol| service.refresh(symbol) }
  end
end
