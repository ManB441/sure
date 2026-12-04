require_relative 'registry'
module CheckmateSharia
  class SearchService
    class InvalidQuery < StandardError; end
    MAX_LENGTH = 512
    MAX_TOKENS = 80
    def initialize(registry: Registry.new) = @registry = registry
    def search(query:, category: nil, source_id: nil, policy_id: nil)
      raise InvalidQuery, 'Unknown source' if source_id && !@registry.source(source_id)
      raise InvalidQuery, 'Unknown policy' if policy_id && !@registry.policy(policy_id)
      raise InvalidQuery, 'Unknown category' if category && !@registry.rule_categories.include?(category)
      raise InvalidQuery, 'Query must be text' unless query.is_a?(String) && query.valid_encoding?
      raise InvalidQuery, 'Query too long' if query.length > MAX_LENGTH
      tree = Parser.new(query).parse
      @registry.rules.select do |r|
        next false if category && r['category'] != category
        next false if source_id && !r['source_ids'].include?(source_id)
        next false if policy_id && @registry.policy(policy_id).fetch('rule_versions')[r['rule_id']] != r['version']
        fields = [r['rule_id'],r['category'],r['explanation_en'],*r.fetch('keywords_ar',[]),*r.fetch('keywords_en',[]),*r.fetch('evidence',[]).map { |e| e['summary'] }]
        matches?(tree, fields.compact.map { |f| self.class.normalize(f) })
      end
    end
    def self.normalize(s)
      s.unicode_normalize(:nfkc).downcase.gsub(/[\u064B-\u065F\u0670\u0640]/,'').tr('أإآٱى','ااااي').gsub(/\s+/,' ').strip
    end
    private
    def matches?(tree, fields)
      return true unless tree
      op,a,b = tree
      case op
      when :term then fields.any? { |f| f.include?(self.class.normalize(a)) }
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
            @tokens << [:term,m[1]]
          elsif (m=query.match(/\A[()]/))
            @tokens << [m[0]]
          elsif (m=query.match(/\A[^\s()"]+/))
            @tokens << (%w[AND OR NOT].include?(m[0].upcase) ? [m[0].upcase] : [:term,m[0]])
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
        while ['AND','NOT','(', :term].include?(peek)
          consume if peek=='AND'
          t=[:and,t,parse_unary]
        end
        t
      end
      def parse_unary
        if peek=='NOT'; consume; return [:not,parse_unary]; end
        if peek=='('; consume; t=parse_or; raise InvalidQuery,'Expected closing parenthesis' unless peek==')'; consume; return t; end
        raise InvalidQuery,'Expected search term' unless peek==:term
        consume
      end
    end
  end
end
