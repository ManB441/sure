# frozen_string_literal: true

require "strscan"
# Outside Rails, load the registry directly. Under Rails/Zeitwerk the constant
# is already registered for autoload, so the explicit require is skipped.
require_relative "registry" unless defined?(CheckmateSharia::Registry)

module CheckmateSharia
  # ShariaScope Boolean retrieval over the local, read-only registry.
  #
  # Scope: candidate DISCOVERY of rule/classification records for research and
  # evidence context. It never selects religious obligations, never activates a
  # policy and never authorizes a calculation. Exact applied rules come from
  # Registry#active_policy! plus explicit rule IDs/versions, and citations from
  # EvidenceService#lookup.
  #
  # Query language (operators are case-insensitive, English keywords only):
  #   term            normalized substring (default) or whole word (match: :whole_word)
  #   "a phrase"      contiguous phrase inside one field; also “…” and «…»
  #   a b             implicit AND
  #   a AND b, a OR b, NOT a, a NOT b (== a AND NOT b), ( … )
  #   precedence      NOT > AND > OR
  #   empty query     no text constraint: returns every record passing the filters
  #
  # The service performs no I/O, no logging and never echoes query text in
  # error messages, so private context passed in a query cannot leak through it.
  class SearchService
    class InvalidQuery < StandardError; end
    # Raised for unknown or malformed category/source/policy filters.
    # Subclass of InvalidQuery so existing `rescue InvalidQuery` keeps working.
    class InvalidFilter < InvalidQuery; end

    MAX_LENGTH = 512
    MAX_TOKENS = 80
    MATCH_MODES = %i[substring whole_word].freeze
    OPERATORS = %w[AND OR NOT].freeze
    QUOTE_PAIRS = { '"' => '"', "“" => "”", "«" => "»" }.freeze

    CONTROL_CHARS = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/
    # Zero-width, soft hyphen and bidi formatting marks (common in copied Arabic text).
    FORMAT_CHARS = /[\u00AD\u061C\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]/
    # Harakat, Quranic annotation marks, superscript alef, tatweel.
    ARABIC_MARKS = /[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06DC\u06DF-\u06E8\u06EA-\u06ED\u0640]/
    ARABIC_FROM = "أإآٱىةؤئیک٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹"
    ARABIC_TO   = "ااااي" + "ه" + "و" + "ي" + "ي" + "ك" + ("0123456789" * 2)
    # Optional Arabic proclitics for whole-word mode: و/ف + ب/ك/ل or the article.
    ARABIC_PROCLITICS = "(?:[وف]?(?:بال|كال|لل|ال|[بكل])?)"
    TERM_PATTERN = /[^[:space:]()"“”«»]+/

    # Fields searched per rule record (unchanged from V4).
    def self.searchable_fields(rule)
      [ rule["rule_id"], rule["category"], rule["explanation_en"],
       *rule.fetch("keywords_ar", []), *rule.fetch("keywords_en", []),
       *rule.fetch("evidence", []).map { |e| e["summary"] } ].compact.map(&:to_s)
    end

    def self.normalize(text)
      text.to_s.unicode_normalize(:nfkc).downcase
          .gsub(FORMAT_CHARS, "").gsub(ARABIC_MARKS, "")
          .tr(ARABIC_FROM, ARABIC_TO)
          .gsub(/[[:space:]]+/, " ").strip
    end

    # Validates and parses a query; returns the AST with normalized terms, e.g.
    # [:or, [:term, "cash"], [:and, [:term, "gold"], [:not, [:term, "silver"]]]]
    # Returns nil for an empty query. Raises InvalidQuery.
    def self.parse(query) = Parser.new(prepare_query(query)).parse

    def self.prepare_query(query)
      raise InvalidQuery, "Query must be text" unless query.is_a?(String)

      text = begin
        query.encoding == Encoding::UTF_8 ? query : query.encode(Encoding::UTF_8)
      rescue EncodingError
        raise InvalidQuery, "Query must be text"
      end
      raise InvalidQuery, "Query must be text" unless text.valid_encoding?
      raise InvalidQuery, "Query too long" if text.length > MAX_LENGTH
      raise InvalidQuery, "Query contains control characters" if text.match?(CONTROL_CHARS)

      text.unicode_normalize(:nfkc).gsub(FORMAT_CHARS, "")
    end

    def initialize(registry: Registry.new)
      @registry = registry
      @index = registry.rules
                       .sort_by { |r| [ r["rule_id"].to_s, r["version"].to_i ] }
                       .map { |r| [ r, self.class.searchable_fields(r).map { |f| self.class.normalize(f) }.reject(&:empty?).freeze ].freeze }
                       .freeze
      @categories = registry.rules.map { |r| r["category"] }.compact.map(&:to_s).uniq.sort.freeze
    end

    # Rule categories accepted by the category filter. Questionnaire-only
    # categories (e.g. "metal", "loan") are rejected rather than returning [],
    # so an empty result is never mistaken for "no rule applies"; their explicit
    # rule mappings live in ContextService::CATEGORY_RULE_IDS.
    def known_categories = @categories

    # Backward-compatible signature; `match:` is an optional addition.
    # Returns frozen registry rule records, ordered by [rule_id, version].
    def search(query:, category: nil, source_id: nil, policy_id: nil, match: :substring)
      category = filter_value(category, "category")
      source_id = filter_value(source_id, "source")
      policy_id = filter_value(policy_id, "policy")
      raise InvalidFilter, "Unknown category" if category && !@categories.include?(category)
      raise InvalidFilter, "Unknown source" if source_id && !@registry.source(source_id)

      policy = policy_id && @registry.policy(policy_id)
      raise InvalidFilter, "Unknown policy" if policy_id && !policy

      mode = match_mode(match)
      tree = self.class.parse(query)
      matchers = {}
      @index.filter_map do |rule, fields|
        next if category && rule["category"] != category
        next if source_id && !Array(rule["source_ids"]).include?(source_id)
        # Policy filter = draft/candidate membership at the exact version; not endorsement.
        next if policy && policy.fetch("rule_versions")[rule["rule_id"]] != rule["version"]

        rule if evaluate(tree, fields, mode, matchers)
      end
    end

    private

      def filter_value(value, name)
        return nil if value.nil?
        raise InvalidFilter, "Invalid #{name} filter" unless value.is_a?(String) || value.is_a?(Symbol)

        value.to_s
      end

      def match_mode(value)
        mode = value.respond_to?(:to_sym) ? value.to_sym : nil
        raise InvalidQuery, "Unknown match mode" unless MATCH_MODES.include?(mode)

        mode
      end

      def evaluate(node, fields, mode, cache)
        return true unless node

        case node[0]
        when :term then term_match?(node[1], fields, mode, cache)
        when :and then evaluate(node[1], fields, mode, cache) && evaluate(node[2], fields, mode, cache)
        when :or then evaluate(node[1], fields, mode, cache) || evaluate(node[2], fields, mode, cache)
        when :not then !evaluate(node[1], fields, mode, cache)
        else raise InvalidQuery, "Malformed query"
        end
      end

      def term_match?(term, fields, mode, cache)
        return fields.any? { |f| f.include?(term) } if mode == :substring

        regex = (cache[term] ||= word_regex(term))
        fields.any? { |f| regex.match?(f) }
      end

      def word_regex(term)
        prefix = term.match?(/\A\p{Arabic}/) ? ARABIC_PROCLITICS : ""
        Regexp.new("(?<![[:alnum:]])#{prefix}#{Regexp.escape(term)}(?![[:alnum:]])")
      end

      class Parser
        def initialize(query)
          @tokens = tokenize(query)
          @pos = 0
        end

        def parse
          return nil if @tokens.empty?

          tree = parse_or
          raise InvalidQuery, "Unexpected token" if peek
          tree
        end

        private

          def tokenize(query)
            tokens = []
            scanner = StringScanner.new(query)
            until scanner.eos?
              next if scanner.skip(/[[:space:]]+/)

              if (open = scanner.scan(/["“«]/))
                close = Regexp.escape(QUOTE_PAIRS.fetch(open))
                body = scanner.scan(/[^#{close}\r\n]*/)
                raise InvalidQuery, "Malformed quoted phrase" unless scanner.skip(/#{close}/)

                tokens << term(body)
              elsif (paren = scanner.scan(/[()]/))
                tokens << [ paren ]
              elsif (word = scanner.scan(TERM_PATTERN))
                tokens << (OPERATORS.include?(word.upcase) ? [ word.upcase ] : term(word))
              else
                raise InvalidQuery, "Malformed query"
              end
              raise InvalidQuery, "Too many tokens" if tokens.length > MAX_TOKENS
            end
            tokens
          end

          def term(raw)
            normalized = SearchService.normalize(raw)
            raise InvalidQuery, "Empty search term" if normalized.empty?

            [ :term, normalized ]
          end

          def peek = @tokens[@pos]&.first

          def consume
            token = @tokens[@pos]
            @pos += 1
            token
          end

          def parse_or
            tree = parse_and
            while peek == "OR"
              consume
              tree = [ :or, tree, parse_and ]
            end
            tree
          end

          def parse_and
            tree = parse_unary
            while [ "AND", "NOT", "(", :term ].include?(peek)
              consume if peek == "AND"
              tree = [ :and, tree, parse_unary ]
            end
            tree
          end

          def parse_unary
            if peek == "NOT"
              consume
              return [ :not, parse_unary ]
            end
            if peek == "("
              consume
              tree = parse_or
              raise InvalidQuery, "Expected closing parenthesis" unless peek == ")"

              consume
              return tree
            end
            raise InvalidQuery, "Expected search term" unless peek == :term

            consume
          end
      end
  end
end
