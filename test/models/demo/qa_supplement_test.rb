require "test_helper"

class Demo::QaSupplementTest < ActiveSupport::TestCase
  setup do
    @family = Family.create!(name: "QA Demo Family", currency: "USD")
    @admin = @family.users.create!(first_name: "Jack", last_name: "Demo", email: "qa-admin@example.com",
                                   password: "password123", role: :admin, onboarded_at: Time.current)
    @partner = @family.users.create!(first_name: "Eve", last_name: "Demo", email: "qa-partner@example.com",
                                     password: "password123", role: :member, onboarded_at: Time.current)
    generator = Demo::Generator.new(seed: 42)
    generator.send(:create_realistic_categories!, @family)
    generator.send(:create_realistic_accounts!, @family)
  end

  test "running it twice creates nothing the second time" do
    Demo::QaSupplement.new(@family).apply!
    counts = -> { [ Entry, Transfer, Account, Tagging, FamilyMerchant, Rule, RecurringTransaction, Budget ].map(&:count) }
    first = counts.call

    Demo::QaSupplement.new(@family).apply!

    assert_equal first, counts.call
  end

  test "gives the partner their own accounts and shares the household's with them" do
    Demo::QaSupplement.new(@family).apply!

    owned = @family.accounts.where(owner: @partner).pluck(:name)
    assert_equal [ "Eve's Savings", "Everyday Cash Wallet", "Gold Savings" ].sort, owned.sort
    assert_equal "gold", @family.accounts.find_by!(name: "Gold Savings").subtype
    assert_includes @partner.accessible_accounts, @family.accounts.find_by!(name: "Chase Premier Checking")
  end

  test "transfers it records carry transfer kinds" do
    Demo::QaSupplement.new(@family).apply!

    topups = Transfer.joins(inflow_transaction: :entry).where(entries: { name: "ATM Withdrawal to Wallet" })
    assert topups.any?
    topups.each do |transfer|
      assert_equal "funds_movement", transfer.outflow_transaction.kind
      assert_equal "funds_movement", transfer.inflow_transaction.kind
    end
  end

  test "refunds net against the purchase's category" do
    Demo::QaSupplement.new(@family).apply!

    card = @family.accounts.find_by!(name: "Chase Sapphire Reserve")
    refund = card.entries.find_by!(name: "Amazon Refund")
    purchase = card.entries.find_by!(name: "Amazon", idempotency_key: "demo-qa:refund-purchase:amazon")
    assert_equal(-purchase.amount, refund.amount)
    assert_equal purchase.transaction.category, refund.transaction.category
  end
end
