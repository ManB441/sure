require "json"
require "net/http"
require "net/https"
require "uri"

module Zakats
  # Read-only access to ZakatFlow's public daily Nisab price table.
  class NisabPrices
    PROJECT_ID = "pcwdpsoheoiiavkeyeyx"
    PUBLISHABLE_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBjd2Rwc29oZW9paWF2a2V5ZXl4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjY4NTc4NTksImV4cCI6MjA4MjQzMzg1OX0.rynCiAyR1LCfUzp2ytXPSAmpVm5AsSi0ta_1Y03uru4"
    FALLBACK_GOLD_PRICE_PER_OUNCE = BigDecimal("4900")
    FALLBACK_SILVER_PRICE_PER_OUNCE = BigDecimal("73")
    OUNCE_IN_GRAMS = BigDecimal("31.1034768")
    Result = Data.define(:date, :currency, :gold_price_per_ounce, :silver_price_per_ounce, :source)

    def initialize(date: Date.current)
      @date = date
    end

    def call
      row = Rails.cache.fetch(["zakatflow-nisab", @date], expires_in: 1.hour) { fetch_row }
      return fallback_prices unless row

      Result.new(date: Date.iso8601(row.fetch("date")), currency: row.fetch("currency"),
                 gold_price_per_ounce: BigDecimal(row.fetch("gold_price").to_s),
                 silver_price_per_ounce: BigDecimal(row.fetch("silver_price").to_s), source: :live)
    rescue StandardError => error
      Rails.logger.warn("ZakatFlow Nisab prices unavailable: #{error.class}")
      fallback_prices
    end

    private
      def fetch_row
        uri = URI("https://#{PROJECT_ID}.supabase.co/rest/v1/nisab_values")
        uri.query = URI.encode_www_form(select: "date,gold_price,silver_price,currency", "date" => "lte.#{@date.iso8601}", order: "date.desc", limit: 1)
        request = Net::HTTP::Get.new(uri)
        request["apikey"] = ENV.fetch("ZAKATFLOW_SUPABASE_KEY", PUBLISHABLE_KEY)
        request["Authorization"] = "Bearer #{ENV.fetch("ZAKATFLOW_SUPABASE_KEY", PUBLISHABLE_KEY)}"
        request["Accept"] = "application/json"

        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 2, read_timeout: 3) { |http| http.request(request) }
        return unless response.is_a?(Net::HTTPSuccess)

        Array(JSON.parse(response.body)).first
      end

      def fallback_prices
        Result.new(date: @date, currency: "USD", gold_price_per_ounce: FALLBACK_GOLD_PRICE_PER_OUNCE,
                   silver_price_per_ounce: FALLBACK_SILVER_PRICE_PER_OUNCE, source: :fallback)
      end
  end
end

