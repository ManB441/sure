require 'date'
require 'bigdecimal'
require_relative 'registry'
module CheckmateSharia
  class AnswerValidator
    class InvalidAnswer < StandardError; end
    def initialize(registry: Registry.new) = @registry = registry
    def validate!(question_id:, answer:)
      q = @registry.question(question_id) or raise InvalidAnswer, 'Unknown question'
      return 'unknown' if answer == 'unknown'
      allowed = q.fetch('options').map { |o| o.fetch('value') }
      case q.fetch('input_type')
      when 'single_choice'
        raise InvalidAnswer, 'Invalid choice' unless allowed.include?(answer)
      when 'multiple_choice'
        raise InvalidAnswer, 'Invalid choices' unless answer.is_a?(Array) && !answer.empty? && answer.uniq == answer && (answer - allowed).empty?
        raise InvalidAnswer, 'Exclusive choice' if answer.size > 1 && (answer & %w[none unknown]).any?
      when 'decimal'
        numeric!(answer, min: q.fetch('minimum',0), max: q['maximum'])
      when 'date'
        date!(answer)
      when 'object'
        # Composite schemas are candidate contracts. Validate provided fields only;
        # backend must enforce policy-specific required fields before calculation.
        raise InvalidAnswer, 'Expected object' unless answer.is_a?(Hash) && !answer.empty?
        fields = q.fetch('fields').to_h { |f| [f.fetch('key'),f.fetch('type')] }
        answer.each do |k,v|
          type = fields[k] or raise InvalidAnswer, "Unknown field #{k}"
          next if v == 'unknown'
          case type
          when 'money','decimal' then numeric!(v, min: 0, max: k.include?('percentage') ? 100 : (k == 'fraction' ? 1 : nil))
          when 'date' then date!(v)
          when 'currency' then raise InvalidAnswer,'Invalid currency' unless v.is_a?(String) && /\A[A-Z]{3}\z/.match?(v)
          when 'boolean' then raise InvalidAnswer,'Invalid boolean' unless v == true || v == false
          else raise InvalidAnswer,'Invalid text' unless v.is_a?(String) && !v.strip.empty? && v.length <= 500
          end
        end
      else raise InvalidAnswer, 'Unsupported input type'
      end
      answer
    end
    private
    def numeric!(v, min:, max: nil)
      raise InvalidAnswer,'Invalid number' unless v.is_a?(Numeric) || (v.is_a?(String) && /\A\d+(?:\.\d+)?\z/.match?(v))
      n=BigDecimal(v.to_s)
      raise InvalidAnswer,'Number out of range' unless n.finite? && n >= min && (!max || n <= max)
    rescue ArgumentError
      raise InvalidAnswer,'Invalid number'
    end
    def date!(v)
      raise InvalidAnswer,'Invalid date' unless v.is_a?(String) && /\A\d{4}-\d{2}-\d{2}\z/.match?(v)
      Date.iso8601(v)
    rescue ArgumentError
      raise InvalidAnswer,'Invalid date'
    end
  end
end
