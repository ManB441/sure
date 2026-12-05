class Zakat::Assessment < ApplicationRecord
  self.table_name = "zakat_assessments"

  belongs_to :user
  belongs_to :family
  validates :calculation_id, :snapshot, :completed_at, :fingerprint, presence: true
  validate :user_belongs_to_family
  before_update { throw :abort }

  def self.complete!(user:, calculation_id:, calculation:, answers:)
    raise ArgumentError, "Cannot complete an unresolved assessment" if calculation.unresolved

    # Store derived thresholds and converted account amounts too: historical
    # exchange rates or account balances may be corrected after completion.
    snapshot = {
      version: 1, currency: calculation.currency, scope: calculation.scope, profile_id: calculation.profile&.id,
      nisab_choice: calculation.nisab_choice, thresholds: calculation.nisab_thresholds.transform_values { |amount| amount&.to_s("F") },
      metal_prices: calculation.nisab_prices.transform_values(&:snapshot), answers: answers,
      total: calculation.total.to_s("F"), zakat_due: calculation.zakat_due.to_s("F"),
      above_nisab: calculation.above_nisab, hawl: calculation.hawl.to_h,
      accounts: calculation.accounts.map do |row|
        { id: row[:account].id, amount: row[:amount]&.to_s("F"), included_amount: row[:included_amount]&.to_s("F"),
          rule: row[:rule], status: row[:status], hawl_ratio: row[:hawl_ratio]&.to_s("F") }
      end
    }.as_json
    fingerprint = Digest::SHA256.hexdigest(JSON.generate(snapshot))
    user.zakat_assessments.create_or_find_by!(calculation_id: calculation_id, fingerprint: fingerprint) do |assessment|
      assessment.family = user.family
      assessment.snapshot = snapshot
      assessment.completed_at = Time.current
    end
  end

  private
    def user_belongs_to_family
      errors.add(:family, :invalid) if user && family_id != user.family_id
    end
end
