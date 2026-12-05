module Zakats
  # Gold and silver spot prices from Gold API (https://gold-api.com) for Nisab
  # thresholds. Prices are quoted per troy ounce in USD; callers convert to the
  # family currency.
  #
  # Statuses:
  # - :live        validated quote fetched within the last 30 seconds whose
  #                updatedAt is recent
  # - :stale       the latest fetch failed (or the source itself reports an old
  #                update) and a validated quote from the last 24 hours is shown
  #                with its timestamp
  # - :unavailable no validated quote; no prices are returned and the Nisab
  #                cannot be calculated
  class NisabPrices
    BASE_URL = "https://api.gold-api.com".freeze
    SOURCE_NAME = "Gold API".freeze
    SOURCE_URL = "https://gold-api.com".freeze
    GOLD_SYMBOL = "XAU".freeze
    SILVER_SYMBOL = "XAG".freeze
    EXPECTED_CURRENCY = "USD".freeze
    OUNCE_IN_GRAMS = BigDecimal("31.1034768")

    LIVE_CACHE_TTL = 30.seconds
    FAILURE_BACKOFF = 30.seconds
    STALE_AFTER = 15.minutes
    MAX_QUOTE_AGE = 24.hours
    MAX_CLOCK_SKEW = 5.minutes

    LIVE_CACHE_KEY = "zakats/nisab_prices/gold_api/live".freeze
    LAST_GOOD_CACHE_KEY = "zakats/nisab_prices/gold_api/last_good".freeze
    FAILURE_CACHE_KEY = "zakats/nisab_prices/gold_api/failure".freeze

    class InvalidResponse < StandardError; end

    Result = Data.define(:status, :currency, :gold_price_per_ounce, :silver_price_per_ounce,
                         :gold_updated_at, :silver_updated_at, :fetched_at, :error) do
      def available? = status != :unavailable
      def live? = status == :live
      def stale? = status == :stale
      def source_name = SOURCE_NAME
      def source_url = SOURCE_URL

      def gold_price_per_gram
        gold_price_per_ounce && gold_price_per_ounce / OUNCE_IN_GRAMS
      end

      def silver_price_per_gram
        silver_price_per_ounce && silver_price_per_ounce / OUNCE_IN_GRAMS
      end

      # The older of the two quotes, so a threshold is never presented as
      # fresher than its least recent input.
      def updated_at
        [ gold_updated_at, silver_updated_at ].compact.min
      end
    end

    def initialize(family: nil, now: Time.current)
      @family = family
      @now = now
    end

    def call
      if (cached = Rails.cache.read(LIVE_CACHE_KEY))
        return build_result(cached, fetch_failed: false)
      end
      return fallback_to_last_good(Rails.cache.read(FAILURE_CACHE_KEY)) if Rails.cache.exist?(FAILURE_CACHE_KEY)

      quotes = fetch_quotes
      Rails.cache.write(LIVE_CACHE_KEY, quotes, expires_in: LIVE_CACHE_TTL)
      Rails.cache.write(LAST_GOOD_CACHE_KEY, quotes, expires_in: MAX_QUOTE_AGE)
      build_result(quotes, fetch_failed: false)
    rescue InvalidResponse, Faraday::Error, JSON::ParserError, ArgumentError, TypeError => error
      record_failure(error)
      fallback_to_last_good(error_key(error))
    end

    private
      def fetch_quotes
        gold = fetch_quote(GOLD_SYMBOL)
        silver = fetch_quote(SILVER_SYMBOL)

        {
          "currency" => gold.fetch(:currency),
          "gold_price" => gold.fetch(:price).to_s("F"),
          "silver_price" => silver.fetch(:price).to_s("F"),
          "gold_updated_at" => gold.fetch(:updated_at).iso8601,
          "silver_updated_at" => silver.fetch(:updated_at).iso8601,
          "fetched_at" => @now.utc.iso8601
        }
      end

      def fetch_quote(symbol)
        response = connection.get("/price/#{symbol}")
        raise InvalidResponse, "#{symbol}: HTTP #{response.status}" unless response.status == 200

        payload = JSON.parse(response.body.to_s)
        raise InvalidResponse, "#{symbol}: response is not an object" unless payload.is_a?(Hash)
        raise InvalidResponse, "#{symbol}: unexpected symbol #{payload["symbol"].inspect}" unless payload["symbol"] == symbol
        raise InvalidResponse, "#{symbol}: unexpected currency #{payload["currency"].inspect}" unless payload["currency"] == EXPECTED_CURRENCY

        { currency: payload["currency"], price: validated_price(symbol, payload["price"]),
          updated_at: validated_updated_at(symbol, payload["updatedAt"]) }
      end

      def validated_price(symbol, value)
        raise InvalidResponse, "#{symbol}: price is not numeric" unless value.is_a?(Numeric)

        price = BigDecimal(value.to_s)
        raise InvalidResponse, "#{symbol}: price must be positive" unless price.finite? && price.positive?

        price
      end

      def validated_updated_at(symbol, value)
        raise InvalidResponse, "#{symbol}: updatedAt missing" unless value.is_a?(String)

        updated_at = Time.iso8601(value)
        raise InvalidResponse, "#{symbol}: updatedAt is in the future" if updated_at > @now + MAX_CLOCK_SKEW
        raise InvalidResponse, "#{symbol}: updatedAt is older than #{MAX_QUOTE_AGE.inspect}" if updated_at < @now - MAX_QUOTE_AGE

        updated_at
      rescue ArgumentError
        raise InvalidResponse, "#{symbol}: updatedAt is not ISO 8601"
      end

      def connection
        Faraday.new(url: BASE_URL, request: { open_timeout: 2, timeout: 4 }) do |faraday|
          faraday.headers["Accept"] = "application/json"
        end
      end

      def fallback_to_last_good(error)
        last_good = Rails.cache.read(LAST_GOOD_CACHE_KEY)
        result = last_good && build_result(last_good, fetch_failed: true, error: error)
        result&.available? ? result : unavailable(error)
      end

      def build_result(quotes, fetch_failed:, error: nil)
        gold_updated_at = Time.iso8601(quotes.fetch("gold_updated_at"))
        silver_updated_at = Time.iso8601(quotes.fetch("silver_updated_at"))
        oldest = [ gold_updated_at, silver_updated_at ].min
        return unavailable(error || :expired) if oldest < @now - MAX_QUOTE_AGE

        status = fetch_failed || oldest < @now - STALE_AFTER ? :stale : :live
        Result.new(status: status, currency: quotes.fetch("currency"),
                   gold_price_per_ounce: BigDecimal(quotes.fetch("gold_price")),
                   silver_price_per_ounce: BigDecimal(quotes.fetch("silver_price")),
                   gold_updated_at: gold_updated_at.in_time_zone, silver_updated_at: silver_updated_at.in_time_zone,
                   fetched_at: Time.iso8601(quotes.fetch("fetched_at")).in_time_zone, error: error)
      end

      def unavailable(error)
        Result.new(status: :unavailable, currency: nil, gold_price_per_ounce: nil, silver_price_per_ounce: nil,
                   gold_updated_at: nil, silver_updated_at: nil, fetched_at: nil, error: error)
      end

      def error_key(error)
        error.is_a?(InvalidResponse) ? :invalid_response : :request_failed
      end

      # Failures are remembered briefly so an outage does not trigger an HTTP
      # call (and a debug log row) on every page view.
      def record_failure(error)
        Rails.cache.write(FAILURE_CACHE_KEY, error_key(error), expires_in: FAILURE_BACKOFF)
        Rails.logger.warn("Gold API Nisab prices unavailable: #{error.class}: #{error.message}")
        DebugLogEntry.capture(
          category: "zakat_nisab_prices",
          level: "warn",
          message: "Gold API Nisab price fetch failed: #{error.class}: #{error.message}",
          source: self.class.name,
          provider_key: "gold_api",
          family: @family,
          metadata: { endpoint: BASE_URL, symbols: [ GOLD_SYMBOL, SILVER_SYMBOL ], error_class: error.class.name }
        )
      end
  end
end
