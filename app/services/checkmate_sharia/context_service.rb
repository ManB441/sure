require_relative 'registry'
require_relative 'search_service'
require_relative 'evidence_service'

module CheckmateSharia
  # Structured, internal retrieval for the Zakat backend. Candidate discovery is
  # deterministic and never authorizes a calculation or selects a policy.
  class ContextService
    class InvalidContext < StandardError; end

    CATEGORY_RULE_IDS = {
      'cash' => %w[R03],
      'metal' => %w[R09 R10],
      'property' => %w[R11],
      'vehicle' => %w[R15],
      'investments' => %w[R12],
      'pension' => %w[R17],
      'crypto' => %w[R16],
      'business' => %w[R13],
      'receivables' => %w[R14],
      'other_assets' => %w[R18],
      'credit_card' => %w[R04],
      'loan' => %w[R04],
      'liabilities' => %w[R04],
      'ownership' => %w[R06],
      'external_assets' => %w[R07],
      'missing_data' => %w[R08],
      'payments' => %w[R19]
    }.freeze

    RULE_CATEGORY_ALIASES = {
      'credit_card' => 'liabilities',
      'loan' => 'liabilities'
    }.freeze

    CLASSIFICATION_KINDS = %w[engineering_classification engineering_safeguard].freeze

    def initialize(registry: Registry.new, search_service: nil, evidence_service: nil)
      @registry = registry
      @search_service = search_service || SearchService.new(registry: registry)
      @evidence_service = evidence_service || EvidenceService.new(registry: registry)
    end

    # `facts` must be server-derived, authorized, normalized, and keyed by
    # registry field keys. `required_fields` must come from backend policy logic.
    # `question_category` can differ from a financial category, as with external
    # asset questions, which are stored under the assessment's `general` scope.
    def retrieve(category:, facts:, required_fields:, scope: 'asset', question_category: nil, policy_id: nil)
      question_category ||= category
      validate_context!(category, question_category, scope, facts, required_fields)

      questions = @registry.questions_for(
        category: question_category,
        facts: facts,
        required_fields: required_fields,
        scope: scope
      )
      missing_fields = @registry.missing_fields(facts: facts, required_fields: required_fields)
      mapped_fields = questions.map { |question| question.fetch('field_key') }.uniq
      unmapped_required_fields = required_fields.uniq - mapped_fields
      candidate_ids = (CATEGORY_RULE_IDS.fetch(category, []) + questions.flat_map { |question| question.fetch('rule_ids') }).uniq

      candidate_rules = retrieve_candidate_rules(candidate_ids)
      evidence = candidate_rules.map do |rule|
        @evidence_service.lookup(rule_id: rule.fetch('rule_id'), version: rule.fetch('version'))
      end

      {
        'contract_version' => 1,
        'category' => category,
        'question_category' => question_category,
        'scope' => scope,
        'status' => missing_fields.empty? && unmapped_required_fields.empty? ? 'candidates_ready_for_backend_review' : 'missing_information',
        'candidate_rules' => candidate_rules,
        'classifications' => candidate_rules.select { |rule| CLASSIFICATION_KINDS.include?(rule['kind']) },
        'candidate_rule_ids' => candidate_rules.map { |rule| rule.fetch('rule_id') },
        'required_fields' => required_fields.uniq,
        'missing_fields' => missing_fields,
        'unmapped_required_fields' => unmapped_required_fields,
        'questions' => questions,
        'evidence' => evidence,
        'policy_applicability' => policy_applicability(policy_id, candidate_rules),
        'calculation_authorized' => false,
        'limitations' => limitations(candidate_rules, missing_fields, unmapped_required_fields, policy_id)
      }
    end

    private

      def validate_context!(category, question_category, scope, facts, required_fields)
        unless CATEGORY_RULE_IDS.key?(category) || @registry.question_categories.include?(category)
          raise InvalidContext, "Unknown financial category: #{category}"
        end
        unless @registry.question_categories.include?(question_category) && @registry.question_scopes.include?(scope)
          raise InvalidContext, 'Unknown question category or scope'
        end
        unless facts.is_a?(Hash) && facts.keys.all? { |key| key.is_a?(String) }
          raise InvalidContext, 'Facts must be a hash with string keys'
        end
        unless required_fields.is_a?(Array) && required_fields.all? { |field| field.is_a?(String) }
          raise InvalidContext, 'Required fields must be an array of strings'
        end
      end

      def retrieve_candidate_rules(rule_ids)
        return [] if rule_ids.empty?

        mapped = @registry.rules.select { |rule| rule_ids.include?(rule.fetch('rule_id')) }
        raise InvalidContext, 'Context mapping references an unknown rule' unless mapped.size == rule_ids.uniq.size

        by_category = mapped.group_by { |rule| rule.fetch('category') }
        retrieved = by_category.flat_map do |rule_category, rules|
          searched = @search_service.search(query: '', category: rule_category)
          ids = rules.map { |rule| rule.fetch('rule_id') }
          searched.select { |rule| ids.include?(rule.fetch('rule_id')) }
        end
        ordered_ids = rule_ids.uniq
        retrieved.sort_by { |rule| ordered_ids.index(rule.fetch('rule_id')) }
      end

      def policy_applicability(policy_id, candidate_rules)
        active_policy_ids = @registry.active_policies.map { |policy| policy.fetch('policy_id') }
        return { 'status' => 'no_policy_selected', 'active_policy_ids' => active_policy_ids } if policy_id.nil?

        policy = @registry.policy(policy_id)
        return { 'status' => 'unsupported_policy', 'policy_id' => policy_id, 'active_policy_ids' => active_policy_ids } unless policy

        versions = policy.fetch('rule_versions')
        mapped = candidate_rules.select do |rule|
          versions[rule.fetch('rule_id')] == rule.fetch('version') && policy.fetch('rule_ids').include?(rule.fetch('rule_id'))
        end.map { |rule| rule.fetch('rule_id') }

        {
          'status' => policy['status'] == 'active' ? 'requires_backend_validation' : 'inactive_candidate',
          'policy_id' => policy_id,
          'policy_status' => policy['status'],
          'release_priority' => policy['release_priority'],
          'mapped_candidate_rule_ids' => mapped,
          'active_policy_ids' => active_policy_ids
        }
      end

      def limitations(candidate_rules, missing_fields, unmapped_required_fields, policy_id)
        messages = ['Candidate retrieval does not select religious obligations or authorize calculation.']
        messages << 'No active calculation policy is available.' if @registry.active_policies.empty?
        messages << 'Some required information is missing or unknown.' if missing_fields.any?
        messages << 'Some required fields have no questionnaire mapping.' if unmapped_required_fields.any?
        messages << 'One or more candidate rules are not reviewed for calculation.' if candidate_rules.any? { |rule| rule['review_status'] != 'reviewed' || rule['executable'] != true }
        messages << 'The requested policy is not active.' if policy_id && @registry.policy(policy_id) && @registry.policy(policy_id)['status'] != 'active'
        messages
      end
  end
end
