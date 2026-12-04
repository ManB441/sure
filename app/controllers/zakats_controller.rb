class ZakatsController < ApplicationController
  ANSWER_KEYS = %w[gold_zakatable investments_zakatable property_zakatable debts_deductible].freeze
  CHOICE_KEYS = %w[gold_treatment investment_type property_use debt_treatment].freeze

  def show
    @step = %w[intro scope report result].include?(params[:step]) ? params[:step] : "intro"
    accessible_accounts = Current.user.accessible_accounts.visible.included_in_reports.included_in_finances_for(Current.user)
    @profile_account_counts = accessible_accounts.group(:owner_id).count
    visible_profile_ids = (@profile_account_counts.keys + [ Current.user.id ]).uniq
    @individual_profiles = Current.family.users.where(active: true, id: visible_profile_ids).order(:created_at)

    selected_profile_id = params[:profile_id].presence
    selected_profile_id ||= params[:scope].to_s.delete_prefix("user:") if params[:scope].to_s.start_with?("user:")
    @selected_profile = @individual_profiles.find_by(id: selected_profile_id) || Current.user
    @scope = params[:scope] == "family" ? "family" : "individual"
    @scope_value = @scope == "family" ? "family" : "user:#{@selected_profile.id}"
    @scope_params = @scope == "family" ? { scope: "family" } : { scope: "individual", profile_id: @selected_profile.id }
    @scope_label = @scope == "family" ? t(".scope.family") : @selected_profile.display_name
    @family_account_count = accessible_accounts.count
    @assets = demo_assets.fetch(@scope)
    @answers = ANSWER_KEYS.index_with { |key| params[key].presence }
    @choices = CHOICE_KEYS.index_with { |key| params[key].presence }
    @resolved_amounts = ANSWER_KEYS.index_with { |key| amount_for(key) }
    @unresolved_categories = %w[gold investments property debts].reject do |category|
      @resolved_amounts.fetch(answer_key_for(category)).present?
    end
    @flow_params = (@answers.merge(@choices)).symbolize_keys.compact
    @step = "report" if @step == "result" && @unresolved_categories.any?

    @nisab_choice = %w[gold silver].include?(params[:nisab]) ? params[:nisab] : nil
    @nisab_amount = { "gold" => 5000.to_d, "silver" => 1000.to_d }[@nisab_choice]
    @hawl_met = %w[yes no].include?(params[:hawl_met]) ? params[:hawl_met] : nil
    zakatable_answers = @resolved_amounts.values_at("gold_zakatable", "investments_zakatable", "property_zakatable")
    @zakatable_total = @assets.fetch("cash") + zakatable_answers.compact.sum
    @net_zakatable_total = [ @zakatable_total - (@resolved_amounts["debts_deductible"] || 0.to_d), 0.to_d ].max
    @above_nisab = @nisab_amount.present? && @net_zakatable_total >= @nisab_amount
    @zakat_due = @above_nisab && @hawl_met == "yes" ? @net_zakatable_total * 0.025 : 0.to_d
  end

  private
    def demo_assets
      {
        "individual" => { "cash" => 7200.to_d, "gold" => 1800.to_d, "investments" => 5600.to_d, "property" => 12000.to_d, "debts" => 1600.to_d },
        "family" => { "cash" => 18400.to_d, "gold" => 5200.to_d, "investments" => 12000.to_d, "property" => 60000.to_d, "debts" => 6900.to_d }
      }
    end

    def answer_key_for(category)
      { "gold" => "gold_zakatable", "investments" => "investments_zakatable",
        "property" => "property_zakatable", "debts" => "debts_deductible" }.fetch(category)
    end

    def amount_for(key)
      category = key.delete_suffix("_zakatable").delete_suffix("_deductible")
      total = @assets.fetch(category)
      entered_amount = bounded_amount(key, @answers[key], total)

      case category
      when "gold"
        { "include_all" => total, "exclude_personal" => 0.to_d, "custom" => entered_amount }[@choices["gold_treatment"]]
      when "investments"
        { "trading" => total, "long_term" => entered_amount, "custom" => entered_amount }[@choices["investment_type"]]
      when "property"
        { "personal_use" => 0.to_d, "resale" => total, "rental_other" => entered_amount }[@choices["property_use"]]
      when "debts"
        { "no_deduction" => 0.to_d, "due_within_year" => entered_amount, "custom" => entered_amount }[@choices["debt_treatment"]]
      end
    end

    def bounded_amount(key, value, total)
      return nil if value.blank?

      amount = BigDecimal(value.to_s)
      amount.finite? ? amount.clamp(0.to_d, total) : 0.to_d
    rescue ArgumentError
      0.to_d
    end
end
