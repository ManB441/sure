# Server-side, per signed-in user and browser session; nothing here enters the
# shared metal cache or a URL. A new calculation explicitly clears overrides.
class Zakat::CalculationSession
  def initialize(user:, session:, service: Zakat::MetalPriceService.new)
    @user, @session, @service = user, session, service
    @key = "zakat_calculation:#{user.id}"
  end

  def id
    change { |state| state["id"] ||= SecureRandom.uuid }
  end

  def prices
    { "gold" => "XAU", "silver" => "XAG" }.transform_values do |symbol|
      attrs = @session.data.dig(@key, "prices", symbol)
      manual = attrs && @service.manual(symbol, **attrs.symbolize_keys)
      manual&.usable? ? manual : @service.call(symbol)
    end
  end

  def set_price(symbol, price:, currency:, unit:)
    result = @service.manual(symbol, price: price, currency: currency, unit: unit)
    return result unless result.usable?

    change do |state|
      state["id"] ||= SecureRandom.uuid
      state["prices"] ||= {}
      state["prices"][symbol] = { "price" => price.to_s, "currency" => currency, "unit" => unit,
                                  "timestamp" => result.timestamp.iso8601(6) }
    end
    result
  end

  def reset!
    @session.with_lock do
      @session.data.delete(@key)
      @session.save!
    end
  end

  private
    def change
      @session.with_lock do
        state = @session.data[@key] ||= {}
        result = yield state
        @session.save!
        result
      end
    end
end
