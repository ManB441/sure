require 'json'
module CheckmateSharia
  class Registry
    class InvalidRegistry < StandardError; end
    class InvalidQuestionContext < StandardError; end
    class InactivePolicy < StandardError; end
    DEFAULT_PATH = File.expand_path('../../../config/checkmate_sharia/registry.json', __dir__)
    def initialize(path: DEFAULT_PATH)
      @data = JSON.parse(File.read(path))
      @sources = @data.fetch('sources')
      @rules = index(@data.fetch('rules'), 'rule_id', versioned: true)
      @policies = index(@data.fetch('profiles'), 'policy_id')
      @questions = index(@data.fetch('questions'), 'question_id')
      validate!
      freeze_tree(@data)
    end
    def methodology_strategy = @data.fetch('methodology_strategy')
    def rules = @rules.values
    def rule_categories = rules.map { |rule| rule.fetch('category') }.uniq.freeze
    def policies = @policies.values
    def rule(id, version: 1) = @rules[[id.to_s, version]]
    def policy(id) = @policies[id.to_s]
    def question(id) = @questions[id.to_s]
    def source(id) = @sources[id.to_s]
    def questions = @questions.values
    # Research metadata only: does not make any linked question mandatory.
    def questions_for_rule(rule_id, version: 1)
      r = rule(rule_id, version: version)
      return [] unless r
      questions.select { |q| q.fetch('rule_ids').include?(r['rule_id']) }
    end
    def question_categories = questions.map { |question| question.fetch('category') }.uniq.freeze
    def question_scopes = questions.map { |question| question.fetch('scope') }.uniq.freeze
    def active_policies = policies.select { |p| begin; active_policy!(p['policy_id']); true; rescue InactivePolicy; false; end }
    def active_policy!(id)
      p = policy(id)
      unless p && p['status'] == 'active' && p['executable'] == true && p.fetch('activation_evidence', {}).values_at('religious_review','implementation_test_reference','integration_test_reference').all? { |v| v.is_a?(String) && !v.strip.empty? } && p['rule_ids'].all? { |rid| r = rule(rid, version: p.fetch('rule_versions').fetch(rid)); r && r['review_status'] == 'reviewed' && r['executable'] == true }
        raise InactivePolicy, 'Policy is not approved for calculation'
      end
      p
    end
    # Caller must supply authorized, normalized facts and policy-required field keys.
    # This method is metadata-only; it does not decide religious eligibility.
    def questions_for(category:, facts:, required_fields:, scope: 'asset')
      unless facts.is_a?(Hash) && facts.keys.all? { |key| key.is_a?(String) }
        raise InvalidQuestionContext, 'Facts must be a hash with string keys'
      end
      unless required_fields.is_a?(Array) && required_fields.all? { |field| field.is_a?(String) }
        raise InvalidQuestionContext, 'Required fields must be an array of strings'
      end
      unless question_categories.include?(category) && question_scopes.include?(scope)
        raise InvalidQuestionContext, 'Unknown question category or scope'
      end

      @questions.values.select do |q|
        next false unless q['scope'] == scope && (q['category'] == category || (scope == 'asset' && q['category'] == 'ownership'))
        f = q['field_key']; next false unless required_fields.include?(f)
        next false unless missing_value?(facts[f])
        condition = q.dig('show_when','answer_condition')
        !condition || (Array(facts[condition['field_key']]) & condition['values']).any?
      end
    end

    def missing_fields(facts:, required_fields:)
      unless facts.is_a?(Hash) && facts.keys.all? { |key| key.is_a?(String) }
        raise InvalidQuestionContext, 'Facts must be a hash with string keys'
      end
      unless required_fields.is_a?(Array) && required_fields.all? { |field| field.is_a?(String) }
        raise InvalidQuestionContext, 'Required fields must be an array of strings'
      end

      required_fields.uniq.select { |field| missing_value?(facts[field]) }
    end
    private
    def index(rows, field, versioned: false)
      rows.each_with_object({}) do |row,h|
        key = versioned ? [row.fetch(field),row.fetch('version')] : row.fetch(field)
        raise InvalidRegistry, "Duplicate #{key}" if h.key?(key)
        h[key] = row
      end.freeze
    end
    def validate!
      @rules.each_value do |r|
        r.fetch('source_ids').each { |id| raise InvalidRegistry, "Unknown source #{id}" unless source(id) }
        r.fetch('required_inputs').each do |field|
          raise InvalidRegistry, 'Rule required inputs must be non-empty strings' unless field.is_a?(String) && !field.strip.empty?
        end
        r.fetch('evidence').each do |item|
          source_id = item.fetch('source_id')
          raise InvalidRegistry, "Unknown evidence source #{source_id}" unless source(source_id)
          raise InvalidRegistry, "Evidence source #{source_id} missing from rule #{r['rule_id']}" unless r.fetch('source_ids').include?(source_id)
          raise InvalidRegistry, 'Evidence summary and verification status are required' if item['summary'].to_s.strip.empty? || item['verification_status'].to_s.strip.empty?
        end
        if r.key?('question_ids') && r['question_ids'].sort != questions_for_rule(r['rule_id'], version: r['version']).map { |q| q['question_id'] }.sort
          raise InvalidRegistry, 'Rule-question mapping mismatch'
        end
        if r['executable'] && (r['review_status'] != 'reviewed' || (r['kind'] == 'religious_candidate' && r['source_ids'].empty?))
          raise InvalidRegistry, 'Unreviewed or unsourced executable rule'
        end
      end
      @policies.each_value do |p|
        versions = p.fetch('rule_versions')
        raise InvalidRegistry, 'Policy version mapping mismatch' unless versions.keys.sort == p.fetch('rule_ids').sort
        versions.each { |id,v| raise InvalidRegistry, "Unknown rule version #{id}:#{v}" unless rule(id, version: v) }
        p.fetch('source_ids').each { |id| raise InvalidRegistry, "Unknown policy source #{id}" unless source(id) }
      end
      @questions.values.each do |item|
        item.fetch('rule_ids').each { |id| raise InvalidRegistry, "Unknown rule #{id}" unless rule(id) }
      end
      @questions.each_value do |q|
        q.fetch('source_ids', []).each { |id| raise InvalidRegistry, "Unknown source #{id}" unless source(id) }
        options = q.fetch('options').map { |o| o.fetch('value') }
        raise InvalidRegistry, 'Duplicate option' unless options.uniq == options
        raise InvalidRegistry, 'Question category and scope are required' if q['category'].to_s.empty? || q['scope'].to_s.empty?
        raise InvalidRegistry, "Unknown question input type #{q['input_type']}" unless %w[single_choice multiple_choice decimal date object].include?(q['input_type'])

        if condition_field = q.dig('show_when', 'answer_condition', 'field_key')
          raise InvalidRegistry, "Unknown answer-condition field #{condition_field}" unless @questions.values.any? { |candidate| candidate['field_key'] == condition_field }
        end

        field_keys = q.fetch('fields', []).map { |field| field.fetch('key') }
        raise InvalidRegistry, 'Duplicate composite field' unless field_keys.uniq == field_keys
        q.fetch('fields', []).each do |field|
          raise InvalidRegistry, "Unknown composite field type #{field['type']}" unless %w[money decimal date currency boolean text].include?(field['type'])
        end
      end
    end

    def missing_value?(value)
      value.nil? || value == 'unknown' || (value.respond_to?(:empty?) && value.empty?) || (value.is_a?(String) && value.strip.empty?)
    end
    def freeze_tree(x)
      case x
      when Hash then x.each { |k,v| freeze_tree(k); freeze_tree(v) }
      when Array then x.each { |v| freeze_tree(v) }
      end
      x.freeze
    end
  end
end
