# Shared across web and Sidekiq processes even when Rails.cache is a memory/null store.
class Zakat::MetalPriceStore
  RELEASE_LOCK = <<~LUA.freeze
    if redis.call('GET', KEYS[1]) == ARGV[1] then
      return redis.call('DEL', KEYS[1])
    end
    return 0
  LUA
  WRITE_STATE = <<~LUA.freeze
    if redis.call('GET', KEYS[1]) == ARGV[1] then
      redis.call('SET', KEYS[2], ARGV[2])
      return 1
    end
    return 0
  LUA

  def initialize(prefix: "sure:zakat:metal_prices:v1", lease:)
    @prefix = prefix
    @lease = lease
  end

  def read(symbol)
    raw = Sidekiq.redis { |redis| redis.call("GET", key(symbol)) }
    raw ? JSON.parse(raw) : {}
  end

  def with_lock(symbol)
    token = SecureRandom.hex(16)
    acquired = Sidekiq.redis { |redis| redis.call("SET", lock_key(symbol), token, "NX", "PX", (@lease * 1000).ceil) }
    return unless acquired

    begin
      yield token
    ensure
      Sidekiq.redis { |redis| redis.call("EVAL", RELEASE_LOCK, 1, lock_key(symbol), token) }
    end
  end

  # A delayed worker whose lease has expired cannot overwrite its successor.
  def write(symbol, state, token:)
    Sidekiq.redis { |redis| redis.call("EVAL", WRITE_STATE, 2, lock_key(symbol), key(symbol), token, JSON.generate(state)) } == 1
  end

  private
    def key(symbol) = "#{@prefix}:#{symbol}"
    def lock_key(symbol) = "#{key(symbol)}:lock"
end
