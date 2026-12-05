require "timeout"

class Zakat::MetalPriceService
  SYMBOLS = %w[XAU XAG].freeze
  BASE_URL = "https://api.gold-api.com".freeze
  SOURCE = "Gold API".freeze
  OUNCE_IN_GRAMS = BigDecimal("31.1034768")
  MIN_REFRESH_INTERVAL = 30
  UNAVAILABLE_MESSAGE = "We couldn't retrieve a sufficiently recent metal price. Please try again later or enter the current price manually to continue.".freeze

  Result = Data.define(:symbol, :price_per_troy_ounce, :price_per_gram, :currency, :source,
                       :status, :timestamp, :age_seconds, :usable, :error) do
    def usable? = usable
    def unit = "troy_ounce"

    def snapshot
      to_h.merge(price_per_troy_ounce: price_per_troy_ounce&.to_s("F"),
                  price_per_gram: price_per_gram&.to_s("F"), timestamp: timestamp&.iso8601(6), unit: unit).deep_stringify_keys
    end
  end

  class RequestFailure < StandardError
    attr_reader :code, :retryable, :retry_at

    def initialize(code, retryable: false, retry_at: nil)
      @code, @retryable, @retry_at = code, retryable, retry_at
      super(code.to_s)
    end
  end

  def initialize(store: nil, config: Rails.configuration.x.zakat_metal_prices,
                 clock: -> { Time.current }, sleeper: ->(seconds) { sleep(seconds) }, random: Random.new)
    @config, @clock, @sleeper, @random = config, clock, sleeper, random
    # Includes connection + read timeouts and the maximum local jittered delays.
    lease = config.max_attempts * config.request_timeout * 2 +
      (0...config.max_attempts).sum { |n| config.initial_retry_delay * config.backoff_multiplier**n * 1.25 } + 10
    @store = store || Zakat::MetalPriceStore.new(lease: lease)
  end

  # Reads never call the provider. Only refresh jobs perform HTTP requests.
  def call(symbol)
    validate_symbol!(symbol)
    cached_result(symbol, @store.read(symbol))
  rescue RedisClient::Error, JSON::ParserError => error
    log(:cache_failure, symbol, level: "warn", error_class: error.class.name)
    unavailable(symbol, :cache_unavailable)
  end

  def refresh(symbol)
    validate_symbol!(symbol)
    result = @store.with_lock(symbol) do |token|
      state = @store.read(symbol)
      next cached_result(symbol, state) if state.fetch("next_refresh_at", 0) > now.to_f

      refresh_locked(symbol, state, token)
    end
    result || call(symbol)
  rescue RedisClient::Error, JSON::ParserError => error
    log(:cache_failure, symbol, level: "warn", error_class: error.class.name)
    unavailable(symbol, :cache_unavailable)
  end

  # Manual values belong to the caller's calculation session, never this store.
  def manual(symbol, price:, currency:, unit:, timestamp: now)
    validate_symbol!(symbol)
    amount = BigDecimal(price.to_s)
    raise ArgumentError unless amount.finite? && amount.positive?
    raise ArgumentError unless Money::Currency.new(currency).iso_code == currency
    raise ArgumentError unless %w[gram troy_ounce].include?(unit)

    timestamp = Time.iso8601(timestamp) if timestamp.is_a?(String)
    return unavailable(symbol, :expired_manual_price) unless fresh?(timestamp)

    per_ounce = unit == "gram" ? amount * OUNCE_IN_GRAMS : amount
    build_result(symbol, per_ounce, currency, timestamp, :manual, "User-provided")
  rescue ArgumentError, TypeError
    unavailable(symbol, :invalid_manual_price)
  end

  private
    def now = @clock.call

    def validate_symbol!(symbol)
      raise ArgumentError, "Unsupported metal symbol" unless SYMBOLS.include?(symbol)
    end

    def fresh?(timestamp)
      age = now - timestamp
      age >= 0 && age < @config.max_age
    end

    def cached_result(symbol, state)
      quote = state["quote"]
      return unavailable(symbol, (state["error"] || :missing).to_sym) unless quote

      timestamp = Time.iso8601(quote.fetch("timestamp"))
      unless fresh?(timestamp)
        log(:expired_price, symbol, level: "warn", timestamp: timestamp.iso8601)
        return unavailable(symbol, :expired)
      end
      log(:cache_fallback, symbol) if state["error"]
      build_result(symbol, BigDecimal(quote.fetch("price")), "USD", timestamp, :cached, SOURCE)
    end

    def build_result(symbol, price, currency, timestamp, status, source)
      Result.new(symbol: symbol, price_per_troy_ounce: price, price_per_gram: price / OUNCE_IN_GRAMS,
                 currency: currency, source: source, status: status, timestamp: timestamp,
                 age_seconds: now - timestamp, usable: true, error: nil)
    end

    def unavailable(symbol, code)
      Result.new(symbol: symbol, price_per_troy_ounce: nil, price_per_gram: nil, currency: nil,
                 source: SOURCE, status: :unavailable, timestamp: nil, age_seconds: nil, usable: false,
                 error: { code: code.to_s, message: UNAVAILABLE_MESSAGE })
    end

    def refresh_locked(symbol, state, token)
      attempts = 0
      begin
        attempts += 1
        quote = fetch_quote(symbol)
        previous = state["quote"]
        if previous && Time.iso8601(previous.fetch("timestamp")) > Time.iso8601(quote.fetch("timestamp"))
          raise RequestFailure.new(:older_response)
        end
        # Align deadlines with the scheduler's clock boundaries. Counting a
        # full interval after an HTTP response can skip the next cron tick.
        finished_at = now.to_f
        next_tick = ((finished_at / @config.refresh_interval).floor + 1) * @config.refresh_interval
        next_refresh = [ next_tick, finished_at + MIN_REFRESH_INTERVAL ].max
        new_state = { "quote" => quote, "next_refresh_at" => next_refresh }
        return call(symbol) unless @store.write(symbol, new_state, token: token)

        log(:refresh_success, symbol, attempt: attempts, timestamp: quote["timestamp"])
        build_result(symbol, BigDecimal(quote.fetch("price")), "USD", Time.iso8601(quote.fetch("timestamp")), :live, SOURCE)
      rescue RequestFailure => error
        log(:request_failed, symbol, level: "warn", attempt: attempts, code: error.code)
        delay = @config.initial_retry_delay * @config.backoff_multiplier**(attempts - 1)
        delay *= 1 + @random.rand * 0.25
        retry_delay = [ delay, error.retry_at ? error.retry_at - now : 0 ].max
        # Long Retry-After values defer future jobs; they never tie up a worker
        # or extend the bounded distributed-lock lease.
        if error.retryable && attempts < @config.max_attempts && retry_delay <= delay
          log(:retry, symbol, attempt: attempts + 1, delay: retry_delay)
          @sleeper.call(retry_delay)
          retry
        end
        state = state.merge("error" => error.code.to_s,
                            "next_refresh_at" => [ (now + MIN_REFRESH_INTERVAL).to_f, error.retry_at&.to_f || 0 ].max)
        @store.write(symbol, state, token: token)
        cached_result(symbol, state)
      end
    end

    def fetch_quote(symbol)
      response = Timeout.timeout(@config.request_timeout) do
        Faraday.new(url: BASE_URL, request: { timeout: @config.request_timeout, open_timeout: @config.request_timeout }).get("/price/#{symbol}")
      end
      unless response.status == 200
        retryable = [ 408, 425, 429 ].include?(response.status) || response.status >= 500
        raise RequestFailure.new(:"http_#{response.status}", retryable: retryable, retry_at: retry_after(response.headers["retry-after"]))
      end
      payload = JSON.parse(response.body, decimal_class: BigDecimal)
      raise RequestFailure.new(:invalid_response) unless payload.is_a?(Hash) && payload["symbol"] == symbol && payload["currency"] == "USD"
      if payload.key?("unit") && payload["unit"] != "troy_ounce"
        raise RequestFailure.new(:invalid_unit)
      end
      price = payload["price"]
      raise RequestFailure.new(:invalid_price) unless price.is_a?(Numeric) && price.finite? && price.positive?
      value = payload["updatedAt"]
      raise RequestFailure.new(:invalid_timestamp) unless value.is_a?(String) && value.match?(/(?:Z|[+-]\d{2}:\d{2})\z/)

      timestamp = Time.iso8601(value)
      raise RequestFailure.new(:expired_or_future_timestamp) unless fresh?(timestamp)

      { "price" => BigDecimal(price.to_s).to_s("F"), "timestamp" => timestamp.utc.iso8601(6) }
    rescue Faraday::Error, Timeout::Error
      raise RequestFailure.new(:network_error, retryable: true)
    rescue JSON::ParserError, ArgumentError, TypeError
      raise RequestFailure.new(:invalid_response)
    end

    def retry_after(value)
      return if value.blank?
      return now + value.to_i if value.match?(/\A\d+\z/)

      Time.httpdate(value)
    rescue ArgumentError
      nil
    end

    def log(event, symbol, level: "info", **metadata)
      DebugLogEntry.capture(category: "zakat_metal_prices", level: level, message: "Metal prices: #{event}",
                            source: self.class.name, provider_key: "gold_api", metadata: metadata.merge(symbol: symbol, event: event))
    end
end
