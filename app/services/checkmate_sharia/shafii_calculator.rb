require 'bigdecimal'
require 'date'
module CheckmateSharia
  # Pure Ruby. Server must establish ownership, cohort membership and historical facts.
  class ShafiiCalculator
    RATE = BigDecimal('0.025')
    THRESHOLDS = {'cash'=>85, 'trade'=>85, 'gold'=>85, 'silver'=>595}.freeze
    ZERO = BigDecimal('0')
    class Missing < StandardError; end
    def self.dec(x)
      n = BigDecimal(x.to_s)
      raise Missing, 'invalid decimal' unless n.finite? && n >= 0
      n
    rescue ArgumentError, TypeError
      raise Missing, 'invalid decimal'
    end
    def self.require_fact(ok, message)
      raise Missing, message unless ok
    end
    def self.classify(a)
      k = a.fetch(:kind)
      return ['excluded','SH-DEBT',ZERO] if k == 'liability'
      require_fact(a[:ownership]=='sole', 'sole beneficial ownership not established; joint ownership requires review')
      case k
      when 'cash'
        require_fact(a[:accessible]==true && a[:interest_free]==true,'cash access or interest unresolved')
        ['cash','SH-CASH',dec(a[:balance])]
      when 'property','vehicle','equipment','inventory'
        case a[:purpose]
        when 'personal','operations'
          ['excluded','SH-USE',ZERO]
        when 'rental'
          require_fact(a[:income_accounted]==true,'rental proceeds must be assessed separately')
          ['excluded','SH-RENT',ZERO]
        when 'resale'
          require_fact(a[:acquired_for_trade]==true,'trade acquisition/intention unresolved')
          ['trade','SH-TRADE',dec(a[:wholesale_value])]
        else raise Missing,'asset purpose unresolved'
        end
      when 'trade_cash'
        require_fact(a[:trade_origin_verified]==true && a[:interest_free]==true,'trade cash origin unresolved')
        ['trade','SH-TRADE',dec(a[:balance])]
      when 'gold','silver','metal'
        metal = k=='metal' ? a[:metal] : k
        require_fact(%w[gold silver].include?(metal),'metal type unresolved')
        case a[:purpose]
        when 'personal_jewelry'
          require_fact([true,false].include?(a[:customary_lawful_used]),'jewelry custom/use unresolved')
          return ['excluded','SH-JEWELRY',ZERO] if a[:customary_lawful_used]
          require_fact(a[:zakatable_jewelry_confirmed]==true,'non-exempt jewelry classification unresolved')
        when 'savings','bullion' then nil
        when 'trade'
          require_fact(a[:acquired_for_trade]==true,'metal trade intention unresolved')
          return ['trade','SH-TRADE',dec(a[:wholesale_value])]
        else raise Missing,'metal purpose unresolved'
        end
        purity=dec(a[:purity_fraction]); require_fact(purity>0 && purity<=1,'invalid purity')
        [metal,'SH-METAL',dec(a[:metal_weight_grams])*purity]
      when 'receivable'
        require_fact(a[:recoverability]=='recoverable','deferred or doubtful debt requires separate past-year assessment')
        require_fact(%w[cash trade].include?(a[:origin]),'receivable origin unresolved')
        [a[:origin],'SH-RECEIVABLE',dec(a[:balance])]
      when 'investment'
        require_fact(a[:permissible_verified]==true && a[:company_zakat_resolved]==true,'investment permissibility or company payment unresolved')
        case a[:purpose]
        when 'resale'
          require_fact(a[:acquired_for_trade]==true,'share acquisition intention unresolved')
          ['trade','SH-SHARES-TRADE',dec(a[:market_value])]
        when 'long_term'
          require_fact(a[:underlying_verified]==true && a[:dividends_accounted]==true,'underlying zakatable share or dividends unresolved')
          require_fact(a[:allocation_reviewed]==true,'investment pool methodology unresolved')
          require_fact(%w[cash trade].include?(a[:pool_kind]),'investment pool classification unresolved')
          [a[:pool_kind],'SH-SHARES-LONG',dec(a[:zakatable_underlying_value])]
        else raise Missing,'investment intention unresolved'
        end
      else raise Missing,"unsupported asset: #{k}"
      end
    end
    # pools: server-derived, distinct assessment cohorts. Do not infer pool membership
    # from account type alone. A complete pool includes all relevant wealth for its test.
    def self.call(assets:, pools:, currency:, valuation_date:, prices:, scope_complete:, allocation_verified:, historical_obligations_resolved:)
      require_fact(scope_complete==true && allocation_verified==true && historical_obligations_resolved==true,'scope, cohort allocation or earlier obligations unresolved')
      require_fact(currency.is_a?(String)&&currency.match?(/\A[A-Z]{3}\z/),'invalid currency')
      date=Date.iso8601(valuation_date); require_fact(date.iso8601==valuation_date,'invalid date')
      require_fact(assets.is_a?(Array)&&pools.is_a?(Array)&&prices.is_a?(Hash),'invalid input')
      ids=assets.map{|a| a[:id]}; require_fact(ids.all?{|i| !i.nil? && !i.to_s.strip.empty?} && ids.map(&:to_s).uniq.size==ids.size,'duplicate/missing asset ids')
      pids=pools.map{|p| p[:id]}; require_fact(pids.all?{|i| i.is_a?(String)&&!i.empty?} && pids.uniq.size==pids.size,'invalid pool ids')
      rows=assets.map do |a|
        require_fact(a[:currency]==currency,'currency not normalized')
        kind,rule,base=classify(a)
        if kind!='excluded'
          require_fact(pools.any?{|p| p[:id]==a[:pool_id] && p[:kind]==kind},'missing/mismatched pool')
        end
        {id:a[:id],pool_id:a[:pool_id],kind:kind,rule:rule,base:base}
      end
      quote=lambda do |metal|
        q=prices[metal]; require_fact(q.is_a?(Hash)&&q[:verified]==true&&q[:date]==valuation_date&&q[:currency]==currency&&q[:unit]=='gram_pure','missing dated verified pure metal price')
        n=dec(q[:value]); require_fact(n>0,'invalid price'); n
      end
      results=pools.map do |p|
        kind=p[:kind]; require_fact(THRESHOLDS.key?(kind),'unsupported pool type')
        rr=rows.select{|r| r[:kind]!='excluded'&&r[:pool_id]==p[:id]}; require_fact(!rr.empty?,'empty pool')
        base=rr.sum(ZERO){|r|r[:base]}
        metal=%w[gold silver].include?(kind)
        threshold=BigDecimal(THRESHOLDS.fetch(kind).to_s)*(metal ? 1 : quote.call('gold'))
        require_fact(p[:history_complete]==true && p[:lunar_anniversary_verified]==true,'history or lunar period unresolved')
        require_fact(p[:hawl_method]==(kind=='trade' ? 'trade_end' : 'continuous'),'incorrect hawl method')
        require_fact(%w[satisfied not_satisfied].include?(p[:hawl_status]),'hawl unresolved')
        due=base>=threshold && p[:hawl_status]=='satisfied'
        obligation=due ? base*RATE : ZERO
        amount=metal && due ? obligation*quote.call(kind) : obligation
        {id:p[:id],kind:kind,status:due ? 'due' : 'not_due',base:base.to_s('F'),nisab:threshold.to_s('F'),unit:metal ? 'pure_grams' : currency,obligation:obligation.to_s('F'),amount:amount.to_s('F'),rule_ids:(rr.map{|r|r[:rule]}+['SH-NISAB',kind=='trade' ? 'SH-TRADE-HAWL' : 'SH-HAWL']).uniq}
      end
      total=results.sum(ZERO){|r|dec(r[:amount])}
      {status:total>0 ? 'due' : 'not_due',amount:total.to_s('F'),currency:currency,valuation_date:valuation_date,pools:results,breakdown:rows.map{|r|r.merge(base:r[:base].to_s('F'))},estimate:true}
    rescue Missing, KeyError, ArgumentError, TypeError, NoMethodError => e
      {status:'incomplete',amount:nil,reason:e.message}
    end
  end
end
