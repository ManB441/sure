# Adds the scenarios the base demo family leaves out, so a manual QA pass has
# something to look at on every page: accounts owned by the partner (Zakat's
# individual profiles), a cash wallet and a gold holding, strictly regular
# monthly bills the recurring detector can find, education spending, refunds,
# merchants, tags, and six months of budgets that land under, near and over.
#
# Safe to run repeatedly against the same family. Every entry carries an
# idempotency key under KEY_PREFIX and is created only when that key is
# missing; accounts, categories, merchants, tags and rules are found by name
# before being created. Budget lines for the covered months are re-derived
# from that month's actual spending on each run.
class Demo::QaSupplement
  KEY_PREFIX = "demo-qa".freeze
  HISTORY_MONTHS = 12
  BUDGET_MONTHS = 6

  # [name, merchant, amount, day of month, category key, account key]
  MONTHLY_PAYMENTS = [
    [ "Parkside Garage Monthly Rent", "Parkside Garage", 175.00, 1, :rent, :checking ],
    [ "iCloud+ 2TB", "Apple", 9.99, 3, :subscriptions, :checking ],
    [ "Riverside Yoga Studio Membership", "Riverside Yoga Studio", 89.00, 5, :personal_care, :checking ],
    [ "Paramount+ Premium", "Paramount+", 12.99, 7, :subscriptions, :checking ],
    [ "Adobe Creative Cloud", "Adobe", 59.99, 10, :subscriptions, :checking ],
    [ "YouTube Premium", "YouTube", 13.99, 14, :subscriptions, :checking ],
    [ "T-Mobile Wireless", "T-Mobile", 140.00, 18, :phone_internet, :checking ],
    [ "Spectrum Internet", "Spectrum", 79.99, 22, :phone_internet, :checking ],
    [ "Coursera Plus", "Coursera", 59.00, 25, :education, :checking ]
  ].freeze

  # Detected series confirmed as active bills; the rest stay as suggestions
  # so the review strip has something in it.
  CONFIRMED_BILL_MERCHANTS = [ "Parkside Garage", "T-Mobile", "Spectrum", "Paramount+", "YouTube", "Coursera", "Brightline Design Studio" ].freeze

  # Entry name => merchant name, for the base demo's transactions as well as
  # the ones added here.
  MERCHANTS_BY_ENTRY_NAME = {
    "Whole Foods Market" => "Whole Foods", "WholeFoods" => "Whole Foods",
    "Trader Joe's Market" => "Trader Joe's", "Safeway Market" => "Safeway",
    "Netflix" => "Netflix", "Spotify Premium" => "Spotify", "Spotify" => "Spotify",
    "Disney+" => "Disney+", "HBO Max" => "HBO Max", "Amazon Prime" => "Amazon", "Amazon" => "Amazon",
    "Shell Gas" => "Shell", "Exxon Gas" => "Exxon", "BP Gas" => "BP",
    "CVS Pharmacy" => "CVS", "Walgreens" => "Walgreens",
    "Target" => "Target", "Target.com Purchase" => "Target", "Costco Purchase" => "Costco",
    "Starbucks" => "Starbucks", "UberEats" => "Uber Eats",
    "Delta Airlines" => "Delta Air Lines", "Hilton Hotels" => "Hilton", "Expedia" => "Expedia",
    "Apple" => "Apple", "BestBuy" => "Best Buy", "Best Buy" => "Best Buy",
    "ConEd Electric" => "Con Edison", "Verizon Internet" => "Verizon",
    "Amazon Refund" => "Amazon", "Best Buy Price Adjustment" => "Best Buy",
    "Delta Airlines Refund" => "Delta Air Lines",
    "Riverside Community College Tuition" => "Riverside Community College",
    "Campus Bookstore" => "Campus Bookstore",
    "Brightline Design Studio Payroll" => "Brightline Design Studio"
  }.merge(MONTHLY_PAYMENTS.to_h { |name, merchant, *| [ name, merchant ] }).freeze

  attr_reader :family

  def initialize(family, seed: 42)
    @family = family
    @rng = Random.new(seed.to_i)
    @admin = family.users.where(role: %w[admin super_admin]).order(:created_at, :id).first!
    @partner = family.users.where(role: "member").order(:created_at, :id).first || @admin
    @touched_accounts = Set.new
  end

  def apply!
    ActiveRecord::Base.transaction do
      load_categories!
      load_accounts!
      share_accounts_with_family!
      add_monthly_payments!
      add_partner_income_and_savings!
      add_cash_wallet_activity!
      add_gold_valuations!
      add_education_spending!
      add_refunds!
      assign_merchants!
      tag_transactions!
      add_bill_rules!
    end

    sync_touched_accounts!
    build_bills!
    build_budgets!
  end

  private
    def history_start
      (Date.current << HISTORY_MONTHS).beginning_of_month
    end

    # Each month in the history window, as the date `day` falls on in it
    # (clamped to the month's length), up to today.
    def monthly_dates(day)
      (0..HISTORY_MONTHS).filter_map do |offset|
        month = history_start >> offset
        date = Date.new(month.year, month.month, [ day, month.end_of_month.day ].min)
        date if date <= Date.current
      end
    end

    def load_categories!
      find = ->(name) { family.categories.find_by!(name: name) }
      @categories = {
        rent: find.("Rent/Mortgage"), housing: find.("Housing"),
        groceries: find.("Groceries"), restaurants: find.("Restaurants"),
        transportation: find.("Transportation"), personal_care: find.("Personal Care"),
        shopping: find.("Shopping"), travel: find.("Travel"), healthcare: find.("Healthcare"),
        misc: find.("Miscellaneous"), salary: find.("Salary"), investment_income: find.("Investment Income")
      }
      @categories[:education] = family.categories.find_or_create_by!(name: "Education") { |c| c.color = "#0d9488"; c.lucide_icon = "graduation-cap" }
      @categories[:subscriptions] = family.categories.find_or_create_by!(name: "Subscriptions") { |c| c.color = "#8b5cf6"; c.lucide_icon = "repeat" }
      @categories[:phone_internet] = family.categories.find_or_create_by!(name: "Phone & Internet") do |c|
        c.parent = @categories[:housing]
        c.color = "#7f1d1d"
        c.lucide_icon = "wifi"
      end
    rescue ActiveRecord::RecordNotFound => e
      raise ArgumentError, "Demo::QaSupplement needs a family seeded by Demo::Generator (#{e.message})"
    end

    def load_accounts!
      find = ->(name) { family.accounts.find_by!(name: name) }
      @accounts = {
        checking: find.("Chase Premier Checking"),
        sapphire: find.("Chase Sapphire Reserve")
      }

      @accounts[:partner_savings] = account!("Eve's Savings", Depository.new(subtype: "savings"), owner: @partner)
      @accounts[:cash] = account!("Everyday Cash Wallet", Depository.new(subtype: "cash"), owner: @partner)
      @accounts[:gold] = account!("Gold Savings", Investment.new(subtype: "gold"), owner: @partner)
    rescue ActiveRecord::RecordNotFound => e
      raise ArgumentError, "Demo::QaSupplement needs a family seeded by Demo::Generator (#{e.message})"
    end

    def account!(name, accountable, owner:)
      family.accounts.find_by(name: name) ||
        family.accounts.create!(name: name, accountable: accountable, balance: 0, currency: family.currency, owner: owner)
    end

    # Accounts created through the UI are shared with the family when its
    # default sharing is "shared"; the generator creates them directly, so the
    # partner would otherwise see none of the household's accounts.
    def share_accounts_with_family!
      return unless family.share_all_by_default?

      family.accounts.find_each(&:auto_share_with_family!)
    end

    def add_monthly_payments!
      MONTHLY_PAYMENTS.each do |name, _merchant, amount, day, category_key, account_key|
        monthly_dates(day).each do |date|
          entry!(@accounts.fetch(account_key), key: "bill:#{name.parameterize}:#{date.iso8601}",
                 amount: amount, name: name, date: date, category: @categories.fetch(category_key))
        end
      end
    end

    # The partner's paycheck lands in their own savings account, with a raise
    # seven months in, and most of it moves to the joint checking account.
    def add_partner_income_and_savings!
      savings = @accounts[:partner_savings]
      opening!(savings, amount: 6_500, date: history_start - 1.month)

      monthly_dates(28).each_with_index do |date, index|
        salary = index < 7 ? 4_850 : 5_050
        entry!(savings, key: "partner-salary:#{date.iso8601}", amount: -salary,
               name: "Brightline Design Studio Payroll", date: date, category: @categories[:salary])
        transfer!(savings, @accounts[:checking], amount: 3_500, name: "Household Contribution",
                  date: date + 1.day, key: "household-contribution:#{date.iso8601}") if date + 1.day <= Date.current
      end

      monthly_dates(31).each do |date|
        entry!(savings, key: "savings-interest:#{date.iso8601}", amount: -(18 + @rng.rand(0..14)),
               name: "Interest Paid", date: date, category: @categories[:investment_income])
      end
    end

    # Cash drawn from checking at the start of each month and spent in small
    # amounts through it.
    def add_cash_wallet_activity!
      wallet = @accounts[:cash]
      opening!(wallet, amount: 200, date: history_start - 1.day)

      spends = [
        [ "Farmer's Market", 18..45, :groceries ], [ "Food Truck", 9..16, :restaurants ],
        [ "Parking Meter", 4..10, :transportation ], [ "Barber Shop", 25..30, :personal_care ],
        [ "Corner Bakery", 6..14, :restaurants ], [ "Laundromat", 8..12, :misc ]
      ]

      monthly_dates(2).each do |date|
        transfer!(@accounts[:checking], wallet, amount: 300, name: "ATM Withdrawal to Wallet",
                  date: date, key: "cash-topup:#{date.iso8601}")

        spends.each_with_index do |(name, range, category_key), index|
          spend_date = date + (3 + index * 4).days
          next if spend_date > Date.current

          entry!(wallet, key: "cash:#{name.parameterize}:#{spend_date.iso8601}", amount: @rng.rand(range),
                 name: name, date: spend_date, category: @categories.fetch(category_key))
        end
      end
    end

    # Valued rather than traded: a physical-gold holding revalued now and then.
    def add_gold_valuations!
      gold = @accounts[:gold]
      opening!(gold, amount: 9_800, date: 2.years.ago.to_date)
      [ [ 18.months.ago.to_date, 10_400 ], [ 1.year.ago.to_date, 11_200 ], [ 6.months.ago.to_date, 12_900 ] ].each do |date, amount|
        valuation!(gold, kind: "reconciliation", amount: amount, date: date,
                   name: Valuation.build_reconciliation_name(gold.accountable_type))
      end
      valuation!(gold, kind: "current_anchor", amount: 14_600, date: Date.current,
                 name: Valuation.build_current_anchor_name(gold.accountable_type))
    end

    def add_education_spending!
      checking = @accounts[:checking]
      tuition_dates = [ Date.new(history_start.year, 8, 20), Date.new(history_start.year + 1, 1, 15), Date.new(history_start.year + 1, 8, 20) ]
      tuition_dates.select { |date| date.between?(history_start, Date.current) }.each do |date|
        entry!(checking, key: "tuition:#{date.iso8601}", amount: 1_450, name: "Riverside Community College Tuition",
               date: date, category: @categories[:education])
        entry!(checking, key: "books:#{date.iso8601}", amount: @rng.rand(85..190), name: "Campus Bookstore",
               date: date + 4.days, category: @categories[:education]) if date + 4.days <= Date.current
      end
    end

    # Purchases on the card and the refunds that reverse them, in full or in
    # part. A refund is a negative amount in the purchase's category.
    def add_refunds!
      card = @accounts[:sapphire]
      [
        [ 75, "Amazon", 189.99, :shopping, "Amazon Refund", 189.99, 9 ],
        [ 48, "Best Buy", 349.00, :shopping, "Best Buy Price Adjustment", 120.00, 12 ],
        [ 21, "Delta Airlines", 412.00, :travel, "Delta Airlines Refund", 412.00, 6 ]
      ].each do |days_ago, name, amount, category_key, refund_name, refund, refund_after|
        date = days_ago.days.ago.to_date
        category = @categories.fetch(category_key)
        entry!(card, key: "refund-purchase:#{name.parameterize}", amount: amount, name: name, date: date, category: category)
        entry!(card, key: "refund:#{name.parameterize}", amount: -refund, name: refund_name, date: date + refund_after.days, category: category)
      end
    end

    def assign_merchants!
      account_ids = family.accounts.select(:id)
      MERCHANTS_BY_ENTRY_NAME.group_by { |_entry_name, merchant| merchant }.each do |merchant_name, pairs|
        merchant, _created = FamilyMerchant.find_or_create_with_name(family, merchant_name)
        entry_names = pairs.map(&:first)
        transaction_ids = Entry.where(account_id: account_ids, entryable_type: "Transaction", name: entry_names).select(:entryable_id)
        Transaction.where(id: transaction_ids, merchant_id: nil).update_all(merchant_id: merchant.id, updated_at: Time.current)
      end
    end

    def tag_transactions!
      account_ids = family.accounts.select(:id)
      scope = ->(category_ids, since) do
        Entry.where(account_id: account_ids, entryable_type: "Transaction", date: since..Date.current)
             .joins("INNER JOIN transactions ON transactions.id = entries.entryable_id")
             .where(transactions: { category_id: category_ids })
      end

      tag!("Vacation", "#61c9ea", scope.(@categories[:travel].id, 18.months.ago.to_date))
      tag!("Tax Deductible", "#4da568", scope.([ @categories[:healthcare].id, @categories[:education].id ], 1.year.ago.to_date))
      tag!("Subscription", "#805dee", scope.(@categories[:subscriptions].id, history_start))
      tag!("Reimbursable", "#e99537",
           Entry.where(account_id: @accounts[:sapphire].id, entryable_type: "Transaction", name: [ "Hilton Hotels", "Delta Airlines" ],
                       date: 6.months.ago.to_date..Date.current).where("entries.amount > 0"))
    end

    def tag!(name, color, entries)
      tag = family.tags.find_or_create_by!(name: name) { |t| t.color = color }
      transaction_ids = entries.pluck(:entryable_id) - tag.taggings.where(taggable_type: "Transaction").pluck(:taggable_id)
      return if transaction_ids.empty?

      now = Time.current
      Tagging.insert_all(transaction_ids.map { |id| { tag_id: tag.id, taggable_type: "Transaction", taggable_id: id, created_at: now, updated_at: now } })
    end

    # Switched off like the base demo's rules, so they change nothing until
    # someone turns them on or applies them.
    def add_bill_rules!
      group = family.rule_groups.find_or_create_named!("Bills")
      [ [ "T-Mobile", :phone_internet ], [ "Spectrum", :phone_internet ], [ "Coursera", :education ] ].each do |name_contains, category_key|
        category = @categories.fetch(category_key)
        rule_name = "#{name_contains} → #{category.name}"
        next if family.rules.exists?(name: rule_name)

        family.rules.create!(
          name: rule_name, resource_type: "transaction", active: false, rule_group: group,
          conditions_attributes: [ { condition_type: "transaction_name", operator: "like", value: name_contains } ],
          actions_attributes: [ { action_type: "set_transaction_category", value: category.id } ]
        )
      end
    end

    def sync_touched_accounts!
      @touched_accounts.each { |account| Sync.create!(syncable: account).perform }
    end

    # Two bills are declared by hand, due in the future. Then the same
    # detection as the Bills page's "identify" button runs, and a subset is
    # confirmed the way its confirm button does, which rebuilds each bill's
    # paid history. Declaring first lets detection fill every bill's upcoming
    # occurrences in the same run.
    def build_bills!
      [
        { name: "GEICO Auto Insurance", amount: "684.00", frequency_preset: "semiannual",
          first_due_on: next_date_on_day(1, months_ahead: 2), category_id: @categories[:transportation].id },
        { name: "County Property Tax", amount: "4200.00", frequency_preset: "annual",
          first_due_on: next_date_on_day(10, months_ahead: 4), category_id: @categories[:housing].id }
      ].each do |attrs|
        next if family.recurring_transactions.exists?(name: attrs[:name])

        bill = RecurringTransaction::DeclaredBill.new(family: family, user: @admin,
                                                      attrs: attrs.merge(account_id: @accounts[:checking].id, autopay: true)).build
        raise "Could not declare demo bill #{attrs[:name]}: #{bill.errors.full_messages.to_sentence}" unless bill.errors.none? && RecurringTransaction::DeclaredBill.save(bill)
      end

      RecurringTransaction::Pipeline.new(family).run_with_lock!(backfill: true)

      family.recurring_transactions.suggested.includes(:merchant).find_each do |series|
        next unless CONFIRMED_BILL_MERCHANTS.include?(series.merchant&.name)

        series.update!(status: "active")
      end
    end

    def next_date_on_day(day, months_ahead:)
      month = Date.current.beginning_of_month >> months_ahead
      Date.new(month.year, month.month, day).iso8601
    end

    # Budget lines set from each month's actual spending, so the months differ
    # and every state shows: comfortably under, close to the limit, and over.
    # The over-budget categories rotate month by month. The current month is
    # set from the three months before it, with two lines already exceeded.
    def build_budgets!
      parents = family.categories.where(parent_id: nil).where.not(id: income_category_ids).order(:name).to_a

      (1..BUDGET_MONTHS).each do |months_ago|
        month = Date.current.beginning_of_month << months_ago
        budget = Budget.find_or_bootstrap(family, start_date: month, user: @admin)
        next unless budget

        over = parents.rotate(months_ago).first(2).map(&:id)
        near = parents.rotate(months_ago + 2).first(2).map(&:id)
        set_budget_lines!(budget) do |line|
          actual = line.actual_spending.to_d
          factor = if over.include?(line.category_id) then 0.85
          elsif near.include?(line.category_id) then 1.04
          else 1.25
          end
          actual * factor
        end
      end

      current = Budget.find_or_bootstrap(family, start_date: Date.current.beginning_of_month, user: @admin)
      return unless current

      exceeded = family.categories.where(name: [ "Food & Dining", "Shopping" ]).pluck(:id)
      set_budget_lines!(current) do |line|
        if exceeded.include?(line.category_id)
          line.actual_spending.to_d * 0.8
        else
          [ line.avg_monthly_expense.to_d, line.actual_spending.to_d * 1.3 ].max
        end
      end
    end

    def set_budget_lines!(budget)
      budget.budget_categories.reject(&:subcategory?).each do |line|
        target = yield(line)
        line.update_budgeted_spending!(target.positive? ? (target / 10).ceil * 10 : 0)
      end

      budget.update!(budgeted_spending: budget.reload.allocated_spending, expected_income: (expected_income_for(budget) / 100).round * 100)
    end

    # A past month expects what it earned; the month in progress expects the
    # average of the three before it.
    def expected_income_for(budget)
      months = budget.start_date > Date.current.beginning_of_month << 1 ? (1..3).map { |n| budget.start_date << n } : [ budget.start_date ]
      months.sum { |month| family.income_statement.income_totals(period: Period.custom(start_date: month, end_date: month.end_of_month)).total.to_d } / months.size
    end

    def income_category_ids
      family.categories.where(name: [ "Salary", "Freelance", "Investment Income" ]).pluck(:id)
    end

    def entry!(account, key:, amount:, name:, date:, category: nil, kind: "standard")
      full_key = "#{KEY_PREFIX}:#{key}"
      existing = account.entries.find_by(idempotency_key: full_key)
      return existing if existing

      @touched_accounts << account
      account.entries.create!(
        entryable: Transaction.new(category: category, kind: kind),
        amount: amount, name: name, currency: account.currency, date: date, idempotency_key: full_key
      )
    end

    # Legs carry the kinds Transfer::Creator gives a recorded transfer, so
    # reports and budgets leave the move out.
    def transfer!(from, to, amount:, name:, date:, key:)
      outflow = entry!(from, key: "#{key}:out", amount: amount, name: name, date: date,
                       kind: Transfer.kind_for_account(to, from_account: from))
      inflow = entry!(to, key: "#{key}:in", amount: -amount, name: name, date: date, kind: "funds_movement")
      Transfer.find_or_create_by!(inflow_transaction: inflow.entryable, outflow_transaction: outflow.entryable) { |t| t.status = "confirmed" }
    end

    def opening!(account, amount:, date:)
      valuation!(account, kind: "opening_anchor", amount: amount, date: date,
                 name: Valuation.build_opening_anchor_name(account.accountable_type))
    end

    def valuation!(account, kind:, amount:, date:, name:)
      return if account.entries.where(entryable_type: "Valuation", date: date).exists?

      @touched_accounts << account
      account.entries.create!(entryable: Valuation.new(kind: kind), amount: amount, name: name, currency: account.currency, date: date)
    end
end
