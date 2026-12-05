require_relative 'registry'
module CheckmateSharia
  class SearchService
    class InvalidQuery < StandardError; end
    MAX_LENGTH = 512
    MAX_TOKENS = 80
    BOOLEAN_OPERATORS = %w[AND OR NOT].freeze
    UNSUPPORTED_OPERATORS = %w[XOR NEAR].freeze

    def initialize(registry: Registry.new) = @registry = registry

    def search(query:, category: nil, source_id: nil, policy_id: nil)
      raise InvalidQuery, 'Unknown source' if source_id && !@registry.source(source_id)
      raise InvalidQuery, 'Unknown policy' if policy_id && !@registry.policy(policy_id)
      raise InvalidQuery, 'Unknown category' if category && !@registry.rule_categories.include?(category)
      raise InvalidQuery, 'Query must be text' unless query.is_a?(String) && query.valid_encoding?
      raise InvalidQuery, 'Query too long' if query.length > MAX_LENGTH

      tree = Parser.new(query).parse
      @registry.rules.select do |rule|
        matches_filters?(rule, category: category, source_id: source_id, policy_id: policy_id) &&
          matches?(tree, searchable_fields(rule).map { |field| self.class.normalize(field) })
      end.uniq { |rule| [rule['rule_id'], rule['version']] }
        .sort_by { |rule| [rule['rule_id'], rule['version']] }
    end

    def self.normalize(s)
      s.unicode_normalize(:nfkc).downcase.gsub(/[\u064B-\u065F\u0670\u0640]/,'').tr('أإآٱى','ااااي').gsub(/\s+/,' ').strip
    end

    private

    def matches_filters?(rule, category:, source_id:, policy_id:)
      return false if category && rule['category'] != category
      return false if source_id && !rule.fetch('source_ids', []).include?(source_id)
      return false if policy_id && @registry.policy(policy_id).fetch('rule_versions')[rule['rule_id']] != rule['version']

      true
    end

    def searchable_fields(rule)
      source_fields = rule.fetch('source_ids', []).flat_map do |id|
        source = @registry.source(id)
        [id, source && source['institution'], source && source['section']]
      end
      [
        rule['rule_id'], rule['category'], rule['kind'], rule['review_status'],
        rule['comparison_status'], rule['comparison_summary'], rule['explanation_en'],
        *rule.fetch('keywords_ar', []), *rule.fetch('keywords_en', []),
        *rule.fetch('required_inputs', []), *source_fields,
        *rule.fetch('evidence', []).map { |evidence| evidence['summary'] }
      ].compact
    end

    def matches?(tree, fields)
      return true unless tree

      op,a,b = tree
      case op
      when :term
        needle = self.class.normalize(a)
        fields.any? { |field| field.include?(needle) }
      when :phrase
        phrase = self.class.normalize(a)
        boundary = /(?<![\p{Alnum}_])#{Regexp.escape(phrase)}(?![\p{Alnum}_])/u
        fields.any? { |field| boundary.match?(field) }
      when :and then matches?(a,fields) && matches?(b,fields)
      when :or then matches?(a,fields) || matches?(b,fields)
      when :not then !matches?(a,fields)
      end
    end

    class Parser
      def initialize(query)
        query=query.dup; @tokens=[]
        until query.empty?
          if query.sub!(/\A\s+/, '') then next
          elsif (m=query.match(/\A"([^"\r\n]+)"/))
            raise InvalidQuery, 'Malformed quoted phrase' if m[1].include?('\\')
            raise InvalidQuery, 'Empty phrase' if SearchService.normalize(m[1]).empty?

            @tokens << [:phrase,m[1]]
          elsif (m=query.match(/\A[()]/))
            @tokens << [m[0]]
          elsif (m=query.match(/\A(?:&&|\|\||[!^])/))
            raise InvalidQuery, "Unsupported operator #{m[0]}"
          elsif (m=query.match(/\A[^\s()"]+/))
            if unsupported_operator = m[0].match(/[&|!^]+/)
              raise InvalidQuery, "Unsupported operator #{unsupported_operator[0]}"
            end
            operator = m[0].upcase
            raise InvalidQuery, "Unsupported operator #{m[0]}" if UNSUPPORTED_OPERATORS.include?(operator)

            @tokens << (BOOLEAN_OPERATORS.include?(operator) ? [operator] : [:term,m[0]])
          else raise InvalidQuery, 'Malformed quoted phrase'
          end
          query=query[m[0].length..]
          raise InvalidQuery, 'Too many tokens' if @tokens.length > MAX_TOKENS
        end
        @pos=0
      end
      def parse
        return nil if @tokens.empty?
        t=parse_or
        raise InvalidQuery, 'Unexpected token' if peek
        t
      end
      private
      def peek = @tokens[@pos]&.first
      def consume
        t=@tokens[@pos]; @pos+=1; t
      end
      def parse_or
        t=parse_and
        while peek=='OR'; consume; t=[:or,t,parse_and]; end
        t
      end
      def parse_and
        t=parse_unary
        while ['AND','NOT','(', :term, :phrase].include?(peek)
          consume if peek=='AND'
          t=[:and,t,parse_unary]
        end
        t
      end
      def parse_unary
        if peek=='NOT'; consume; return [:not,parse_unary]; end
        if peek=='('; consume; t=parse_or; raise InvalidQuery,'Expected closing parenthesis' unless peek==')'; consume; return t; end
        raise InvalidQuery,'Expected search term' unless [:term, :phrase].include?(peek)
        consume
      end
    end
  end
end
