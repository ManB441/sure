require_relative 'registry'
require 'date'
module CheckmateSharia
  # Engineering scope preflight, not a religious ruling or calculator.
  class PolicyReadiness
    def initialize(registry: Registry.new) = @registry = registry
    def check(policy_id:, assessment:, assets:, liabilities:)
      p = @registry.policy(policy_id)
      return {'status'=>'unsupported','blockers'=>['unknown_policy']} unless p
      blockers = []
      begin
        @registry.active_policy!(policy_id)
      rescue Registry::InactivePolicy
        blockers << 'policy_not_active'
      end
      expected = {'historical_coverage'=>'complete','external_asset_status'=>['none'], 'external_liability_status'=>['none'], 'scope_complete'=>'complete', 'anniversary_status'=>'known'}
      expected.each { |k,v| blockers << k unless assessment[k] == v }
      blockers << 'metal_standard' unless %w[gold silver].include?(assessment['metal_standard'])
      dates = %w[valuation_date previous_zakat_date].map do |k|
        begin
          v = assessment[k]
          raise ArgumentError unless v.is_a?(String) && /\A\d{4}-\d{2}-\d{2}\z/.match?(v)
          Date.iso8601(v)
        rescue ArgumentError
          blockers << k
          nil
        end
      end
      blockers << 'invalid_date_order' if dates.all? && dates[0] <= dates[1]
      blockers << 'verified_lunar_interval' unless assessment['verified_lunar_interval'] == true
      blockers << 'verified_history' unless assessment['verified_history'] == true
      blockers << 'verified_dated_prices' unless assessment['verified_dated_prices'] == true
      blockers << 'liabilities_unresolved' unless liabilities.is_a?(Array) && liabilities.empty? && assessment['liabilities_checked'] == true
      blockers << 'assets_unresolved' unless assets.is_a?(Array) && assessment['assets_checked'] == true
      Array(assets).each_with_index do |a,i|
        unless a.is_a?(Hash) && a['category']=='cash' && a['ownership']=='sole' && a['access_status']=='accessible' && a['interest_status']=='none' && %w[personal savings emergency future_purchase].include?(a['account_purpose'])
          blockers << "asset_#{i}_outside_scope"
        end
      end
      {'status'=>blockers.empty? ? 'ready_for_backend_validation' : 'incomplete','blockers'=>blockers.uniq,'policy_id'=>policy_id}
    end
  end
end
