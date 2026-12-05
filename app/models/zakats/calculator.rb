module Zakats
  # Maps Sure's visible account records to the Shafi'i inputs/rules used by
  # ZakatFlow's calculator. User decisions are passed as per-account answers.
  class Calculator
    GOLD_TYPES = %w[gold].freeze
    RETIREMENT_TYPES = %w[401k roth_401k 403b 457b tsp ira roth_ira sep_ira simple_ira 529_plan hsa sipp workplace_pension_uk rrsp tfsa fhsa rdsp resp dpsp prpp lira rrif lif lrif pension retirement].freeze
    PARTIAL_HAWL_RULES = %i[split_gold partly_accessible_retirement partly_accessible_trust].freeze
    EXCLUDED_HAWL_RULES = %i[
      personal_jewelry_exempt inaccessible_retirement home_exempt rental_principal_exempt
      personal_vehicle_exempt other_asset_ignored trust_inaccessible property_other_ignored
      liability_not_deducted
    ].freeze
    GOLD_NISAB_GRAMS = BigDecimal("85")
    SILVER_NISAB_GRAMS = BigDecimal("595")
    Result = Data.define(:accounts, :total, :unresolved, :nisab_prices, :nisab_thresholds, :nisab_choice, :hawl, :above_nisab, :zakat_due, :currency, :scope, :profile)

    def initialize(accounts:, family:, scope:, profile:, answers:, nisab_choice:)
      @accounts = accounts.to_a
      @family = family
      @scope = scope
      @profile = profile
      @answers = answers.to_h.stringify_keys
      @nisab_choice = %w[gold silver].include?(nisab_choice) ? nisab_choice : "gold"
    end

    def call
      rows = @accounts.map { |account| account_row(account) }
      prices = NisabPrices.new(family: @family).call
      thresholds = nisab_thresholds(prices)
      total = rows.sum(BigDecimal("0")) { |row| row[:included_amount] || BigDecimal("0") }
      unresolved = rows.any? { |row| row[:status] == :needs_input || row[:status] == :unavailable } || thresholds[@nisab_choice].nil?
      above_nisab = !unresolved && total >= thresholds.fetch(@nisab_choice)
      hawl = HawlTracker.new(rows: rows, family: @family, total: total, threshold: thresholds[@nisab_choice]).call
      due = above_nisab && hawl.status == :met ? total * BigDecimal("0.025") : BigDecimal("0")

      Result.new(accounts: rows, total: total, unresolved: unresolved, nisab_prices: prices,
                 nisab_thresholds: thresholds, nisab_choice: @nisab_choice, hawl: hawl,
                 above_nisab: above_nisab, zakat_due: due, currency: @family.primary_currency_code,
                 scope: @scope, profile: @profile)
    end

    private
      def account_row(account)
        amount = converted_balance(account)
        row = { account: account, amount: amount, included_amount: nil, status: :ready, rule: nil, question: nil }
        if amount.nil?
          row[:status] = :unavailable
          row[:rule] = :currency_unavailable
          return row
        end

        case account.accountable_type
        when "Depository", "Crypto"
          row[:included_amount] = amount
          row[:rule] = account.accountable_type == "Crypto" ? :crypto_included : :cash_included
        when "Investment"
          investment_row(row, account, amount)
        when "Property"
          choice_row(row, account, amount, :property, {
            "home" => [0, :home_exempt], "rental" => [0, :rental_principal_exempt],
            "trade" => [amount, :property_for_sale], "land_banking" => [amount, :land_banking],
            "other_include" => [amount, :property_other_included], "other_ignore" => [0, :property_other_ignored]
          })
        when "Vehicle"
          choice_row(row, account, amount, :vehicle, {
            "personal" => [0, :personal_vehicle_exempt], "trade" => [amount, :vehicle_for_trade]
          })
        when "OtherAsset"
          choice_row(row, account, amount, :other_asset, {
            "include" => [amount, :other_asset_included], "ignore" => [0, :other_asset_ignored]
          })
        when "CreditCard", "Loan", "OtherLiability"
          choice_row(row, account, amount, :debt, {
            "keep_shafii" => [BigDecimal("0"), :liability_not_deducted],
            "deduct_full" => [-amount.abs, :liability_custom_deduction],
            "deduct_amount" => [negative_amount(@answers[account.id.to_s + "_included_amount"], amount.abs), :liability_custom_deduction]
          })
        end
        row[:hawl_ratio] = hawl_ratio_for(row)
        row
      end

      def investment_row(row, account, amount)
        subtype = account.subtype.to_s
        if GOLD_TYPES.include?(subtype)
          choice_row(row, account, amount, :gold, {
            "investment" => [amount, :investment_gold], "personal_jewelry" => [0, :personal_jewelry_exempt],
            "split" => [bounded_amount(@answers[account.id.to_s + "_included_amount"], amount), :split_gold]
          })
        elsif RETIREMENT_TYPES.include?(subtype)
          choice_row(row, account, amount, :retirement, {
            "accessible" => [amount, :accessible_retirement], "exclude" => [0, :inaccessible_retirement],
            "partial" => [bounded_amount(@answers[account.id.to_s + "_included_amount"], amount), :partly_accessible_retirement]
          })
        elsif subtype == "trust"
          choice_row(row, account, amount, :trust, {
            "owned" => [amount, :trust_owned], "accessible" => [amount, :trust_accessible],
            "inaccessible" => [0, :trust_inaccessible],
            "partial" => [bounded_amount(@answers[account.id.to_s + "_included_amount"], amount), :partly_accessible_trust]
          })
        else
          row[:included_amount] = amount
          row[:rule] = :investment_market_value
        end
      end

      def choice_row(row, account, amount, kind, options)
        choice = @answers[account.id.to_s]
        unless options.key?(choice)
          row[:status] = :needs_input
          row[:question] = kind
          return row
        end

        included, rule = options.fetch(choice)
        if included.nil?
          row[:status] = :needs_input
          row[:question] = kind
          return row
        end

        row[:included_amount] = included
        row[:rule] = rule
      end

      def bounded_amount(value, total)
        return nil if value.blank?

        amount = BigDecimal(value.to_s)
        amount.finite? ? amount.clamp(BigDecimal("0"), total) : nil
      rescue ArgumentError
        nil
      end

      def negative_amount(value, total)
        amount = bounded_amount(value, total)
        amount.nil? ? nil : -amount
      end

      def hawl_ratio_for(row)
        return BigDecimal("0") unless row[:status] == :ready && row[:included_amount].present?
        return BigDecimal("0") if EXCLUDED_HAWL_RULES.include?(row[:rule])
        return row[:included_amount] / row[:amount] if row[:rule] == :liability_custom_deduction && !row[:amount].zero?
        return row[:included_amount] / row[:amount] if PARTIAL_HAWL_RULES.include?(row[:rule]) && row[:amount].positive?
        return BigDecimal("0") if PARTIAL_HAWL_RULES.include?(row[:rule])

        BigDecimal("1")
      end

      def converted_balance(account)
        money = account.balance_money
        return nil unless money
        return money.amount if money.currency.iso_code == @family.primary_currency_code

        money.exchange_to(@family.primary_currency_code, date: Date.current).amount
      rescue Money::ConversionError
        nil
      end

      # Prices are quoted in the source currency (USD) and converted with the
      # family's exchange rates; without prices or a rate the Nisab stays nil
      # and the calculation is unresolved.
      def nisab_thresholds(prices)
        return { "gold" => nil, "silver" => nil } unless prices.available?

        date = prices.updated_at.to_date
        gold = Money.new(prices.gold_price_per_gram, prices.currency).exchange_to(@family.primary_currency_code, date: date).amount
        silver = Money.new(prices.silver_price_per_gram, prices.currency).exchange_to(@family.primary_currency_code, date: date).amount
        { "gold" => gold * GOLD_NISAB_GRAMS, "silver" => silver * SILVER_NISAB_GRAMS }
      rescue Money::ConversionError
        { "gold" => nil, "silver" => nil }
      end
  end
end
