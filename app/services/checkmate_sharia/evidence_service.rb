require_relative 'registry'
module CheckmateSharia
  class EvidenceService
    def initialize(registry: Registry.new) = @registry = registry
    def lookup(rule_id:, version: 1, policy_id: nil)
      r = @registry.rule(rule_id, version: version)
      return nil unless r
      p = @registry.policy(policy_id)
      active = begin
        p && @registry.active_policy!(policy_id) && p.fetch('rule_versions')[r['rule_id']] == version
      rescue Registry::InactivePolicy
        false
      end
      questions = @registry.questions_for_rule(r['rule_id'], version: version)

      {
        'rule_id' => r['rule_id'],
        'version' => r['version'],
        'category' => r['category'],
        'explanation' => r['explanation_en'],
        'review_status' => r['review_status'],
        'comparison_status' => r['comparison_status'],
        'comparison_summary' => r['comparison_summary'],
        'kind' => r['kind'],
        'calculation_method' => r['calculation_method'],
        'required_inputs' => r['required_inputs'],
        'parameters' => r['parameters'] || {},
        'source_ids' => r['source_ids'],
        'question_ids' => questions.map { |question| question['question_id'] },
        'question_mappings' => questions.map do |question|
          {
            'question_id' => question['question_id'],
            'category' => question['category'],
            'scope' => question['scope'],
            'field_key' => question['field_key'],
            'rule_version' => version
          }
        end,
        'applied_eligible' => !!active,
        'calculation_authorized' => false,
        'policy_id' => policy_id,
        'evidence' => r.fetch('evidence', []).map { |item| item.merge('source' => @registry.source(item['source_id'])) },
        'limitation' => 'Retrieved guidance is a research candidate. It is not a calculation ruling or authorization.'
      }
    end
    def suggestions(category:)
      raise Registry::InvalidRegistry, 'Unknown rule category' unless @registry.rule_categories.include?(category)

      @registry.rules.select { |r| r['category'] == category }.map { |r| r['rule_id'] }
    end
  end
end
