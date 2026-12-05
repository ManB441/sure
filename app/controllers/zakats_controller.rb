class ZakatsController < ApplicationController
  STEPS = %w[intro scope report result].freeze

  def show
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
    @scope_label = @scope == "family" ? t(".scope.family") : @selected_profile.display_name
    @scope_params = @scope == "family" ? { scope: "family" } : { scope: "individual", profile_id: @selected_profile.id }
    @family_account_count = @accessible_accounts.count
    @answers = permitted_answers
    @nisab_choice = %w[gold silver].include?(params[:nisab]) ? params[:nisab] : "gold"
    @hawl_met = %w[yes no].include?(params[:hawl_met]) ? params[:hawl_met] : nil
    if %w[report result].include?(@step)
      @calculation = Zakats::Calculator.new(accounts: @accounts, family: Current.family, scope: @scope,
                                             profile: @selected_profile, answers: @answers,
                                             nisab_choice: @nisab_choice, hawl_met: @hawl_met).call
      @step = "report" if @step == "result" && @calculation.unresolved
    end
  end

  private
    def permitted_answers
      params.fetch(:answers, ActionController::Parameters.new).permit!.to_h
    end
end

