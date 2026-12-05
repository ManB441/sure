module Zakats
  # Estimates whether the currently included wealth has stayed at or above
  # today's selected Nisab for a 354-day lunar-year approximation.
  class HawlTracker
    YEAR_DAYS = 354
    Result = Data.define(:status, :cutoff_date, :start_date, :days_elapsed, :days_required, :account_checks)

    def initialize(rows:, family:, total:, threshold:, as_of: Date.current)
      @rows = rows
      @family = family
      @total = total
      @threshold = threshold
      @as_of = as_of
      @cutoff_date = as_of - YEAR_DAYS
    end

    def call
      return result(:unresolved) if @rows.any? { |row| %i[needs_input unavailable].include?(row[:status]) }
      return result(:no_assets) if @total.zero?
      return result(:unresolved) if @threshold.nil?
      return result(:below_nisab) if @total < @threshold

      series = eligible_rows.map { |row| account_series(row) }
      account_checks = series.map { |entry| entry[:check] }.index_by { |check| check[:account_id] }
      return result(:insufficient_history, account_checks: account_checks) if series.any? { |entry| entry[:incomplete] }

      daily_values = series.index_with { |entry| entry[:initial_amount] }
      qualifying_since = nil

      (@cutoff_date..@as_of).each do |date|
        series.each do |entry|
          daily_values[entry] = entry[:events][date] if entry[:events].key?(date)
        end
        eligible_total = series.sum(BigDecimal("0")) do |entry|
          daily_values.fetch(entry) * entry[:ratio]
        end

        if eligible_total >= @threshold
          qualifying_since ||= date
        else
          qualifying_since = nil
        end
      end

      days_elapsed = qualifying_since ? (@as_of - qualifying_since).to_i : 0
      status = days_elapsed >= YEAR_DAYS ? :met : :not_met
      result(status, start_date: qualifying_since, days_elapsed: days_elapsed, account_checks: account_checks)
    rescue Money::ConversionError
      result(:insufficient_history)
    end

    private
      def eligible_rows
        @eligible_rows ||= @rows.select do |row|
          row[:status] == :ready && row[:hawl_ratio].to_d.positive?
        end
      end

      def account_series(row)
        account = row[:account]
        prior = account.balances.where(currency: account.currency, date: ..@cutoff_date).order(date: :desc).first
        return incomplete_series(account) unless prior

        balances = account.balances.where(currency: account.currency, date: @cutoff_date..@as_of).order(:date).to_a
        snapshots = [ prior, *balances ].uniq { |balance| balance.date }.sort_by(&:date)
        last = snapshots.last
        return incomplete_series(account) unless last && (last.end_balance.to_d - account.balance.to_d).abs <= BigDecimal("0.02")

        amounts = snapshots.index_with { |balance| to_family_currency(balance) }
        events = amounts.each_with_object({}) do |(balance, amount), result|
          result[balance.date] = amount if balance.date >= @cutoff_date
        end
        initial_balance = snapshots.reverse.find { |balance| balance.date <= @cutoff_date }
        return incomplete_series(account) unless initial_balance

        available_days = [ (@as_of - initial_balance.date).to_i, YEAR_DAYS ].min
        {
          initial_amount: amounts.fetch(initial_balance),
          events: events,
          ratio: row[:hawl_ratio],
          check: { account_id: account.id, status: available_days >= YEAR_DAYS ? :covered : :incomplete,
                   oldest_balance_date: initial_balance.date, days_available: available_days }
        }
      rescue Money::ConversionError
        incomplete_series(account)
      end

      def incomplete_series(account)
        { incomplete: true, check: { account_id: account.id, status: :incomplete,
                                     oldest_balance_date: nil, days_available: 0 } }
      end

      def to_family_currency(balance)
        balance.end_balance_money.exchange_to(@family.primary_currency_code, date: balance.date).amount
      end

      def result(status, start_date: nil, days_elapsed: 0, account_checks: {})
        Result.new(status: status, cutoff_date: @cutoff_date, start_date: start_date,
                   days_elapsed: days_elapsed, days_required: YEAR_DAYS, account_checks: account_checks)
      end
  end
end

