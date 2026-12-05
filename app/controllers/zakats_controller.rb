class ZakatsController < ApplicationController
  STEPS = %w[intro scope report result].freeze

  before_action :prepare_calculation, only: %i[show manual_price refresh_prices reset_prices complete]

  def show
    calculate if %w[report result].include?(@step)
  end

  def refresh_prices
    Zakat::RefreshMetalPricesJob.perform_later
    redirect_to zakat_path(**return_params), notice: t("zakats.nisab_prices.refresh_queued")
  end

  def manual_price
    result = price_session.set_price(params[:metal].to_s, **params.require(:manual_price).permit(:price, :currency, :unit).to_h.symbolize_keys)
    redirect_to zakat_path(**return_params), **(result.usable? ? { notice: t("zakats.nisab_prices.manual_saved") } : { alert: result.error[:message] })
  rescue ArgumentError
    redirect_to zakat_path(**return_params), alert: t("zakats.nisab_prices.invalid_manual")
  end

  def reset_prices
    price_session.reset!
    redirect_to zakat_path(step: "scope")
  end

  def complete
    calculate
    if @calculation.unresolved
      redirect_to zakat_path(**return_params), alert: t("zakats.nisab_prices.unavailable_explanation")
      return
    end
    assessment = Zakat::Assessment.complete!(user: Current.user, calculation_id: price_session.id, calculation: @calculation, answers: @answers)
    redirect_to zakat_path(**return_params.merge(step: "result")), notice: t("zakats.nisab_prices.assessment_saved", id: assessment.id)
  end

  private
    def prepare_calculation
      @step = STEPS.include?(params[:step]) ? params[:step] : "intro"
      @accessible_accounts = Current.user.accessible_accounts.visible.included_in_reports.included_in_finances_for(Current.user)
      counts = @accessible_accounts.group(:owner_id).count
      @individual_profiles = Current.family.users.where(active: true, id: (counts.keys + [ Current.user.id ]).uniq).order(:created_at)
      @scope = params[:scope] == "family" ? "family" : "individual"
      profile_id = params[:profile_id].presence || (params[:scope].to_s.delete_prefix("user:") if params[:scope].to_s.start_with?("user:"))
      @selected_profile = @individual_profiles.find_by(id: profile_id) || Current.user
      @scope_value = @scope == "family" ? "family" : "user:#{@selected_profile.id}"
      @accounts = if @scope == "family"
        @accessible_accounts.includes(:accountable, :owner).alphabetically
      else
        @accessible_accounts.where(owner_id: @selected_profile.id).includes(:accountable, :owner).alphabetically
      end
      @scope_label = @scope == "family" ? t("zakats.show.scope.family") : @selected_profile.display_name
      @scope_params = @scope == "family" ? { scope: "family" } : { scope: "individual", profile_id: @selected_profile.id }
      @family_account_count = @accessible_accounts.count
      @answers = permitted_answers
      @nisab_choice = %w[gold silver].include?(params[:nisab]) ? params[:nisab] : "gold"
    end

    def price_session
      @price_session ||= Zakat::CalculationSession.new(user: Current.user, session: Current.session)
    end

    def calculate
      @calculation = Zakats::Calculator.new(accounts: @accounts, family: Current.family, scope: @scope,
                                            profile: @selected_profile, answers: @answers,
                                            nisab_choice: @nisab_choice, prices: price_session.prices).call
      @step = "report" if @step == "result" && @calculation.unresolved
    end

    def return_params
      @scope_params.merge(step: "report", answers: @answers, nisab: @nisab_choice)
    end

    def permitted_answers
      params.fetch(:answers, ActionController::Parameters.new).permit!.to_h
    end
end
