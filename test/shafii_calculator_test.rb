require 'minitest/autorun'
require_relative '../app/services/checkmate_sharia/shafii_calculator'
class ShafiiCalculatorTest < Minitest::Test
  C=CheckmateSharia::ShafiiCalculator
  def asset(**x); {id:'a',kind:'cash',currency:'USD',ownership:'sole',accessible:true,interest_free:true,balance:'20000',pool_id:'p'}.merge(x); end
  def pool(kind='cash',**x); {id:'p',kind:kind,history_complete:true,lunar_anniversary_verified:true,hawl_method:kind=='trade' ? 'trade_end' : 'continuous',hawl_status:'satisfied'}.merge(x); end
  def calc(assets:[asset],pools:[pool],**x)
    price={verified:true,date:'2026-12-05',currency:'USD',unit:'gram_pure',value:'100'}
    C.call(**{assets:assets,pools:pools,currency:'USD',valuation_date:'2026-12-05',prices:{'gold'=>price,'silver'=>price.merge(value:'1')},scope_complete:true,allocation_verified:true,historical_obligations_resolved:true}.merge(x))
  end
  def test_cash; assert_equal '500.0',calc[:amount]; end
  def test_boundary; assert_equal '212.5',calc(assets:[asset(balance:8500)])[:amount]; end
  def test_below; assert_equal '0.0',calc(assets:[asset(balance:8499)])[:amount]; end
  def test_debt; assert_equal '500.0',calc(assets:[asset,asset(id:'b',kind:'liability')])[:amount]; end
  def test_personal; assert_equal '500.0',calc(assets:[asset,asset(id:'b',kind:'property',purpose:'personal')])[:amount]; end
  def test_rent; assert_nil calc(assets:[asset,asset(id:'b',kind:'property',purpose:'rental')])[:amount]; end
  def test_trade; assert_equal '3750.0',calc(assets:[asset(kind:'property',purpose:'resale',acquired_for_trade:true,wholesale_value:150000)],pools:[pool('trade')])[:amount]; end
  def test_trade_wrong_hawl; assert_nil calc(assets:[asset(kind:'inventory',purpose:'resale',acquired_for_trade:true,wholesale_value:150000)],pools:[pool('trade',hawl_method:'continuous')])[:amount]; end
  def test_gold; r=calc(assets:[asset(kind:'gold',purpose:'savings',purity_fraction:'0.875',metal_weight_grams:100)],pools:[pool('gold')]); assert_equal '218.75',r[:amount]; assert_equal '2.1875',r[:pools][0][:obligation]; end
  def test_silver; assert_equal '15.0',calc(assets:[asset(kind:'silver',purpose:'bullion',purity_fraction:1,metal_weight_grams:600)],pools:[pool('silver')])[:amount]; end
  def test_jewelry; assert_equal '0.0',calc(assets:[asset(kind:'gold',purpose:'personal_jewelry',customary_lawful_used:true)],pools:[])[:amount]; end
  def test_receivable; assert_equal '500.0',calc(assets:[asset(kind:'receivable',origin:'cash',recoverability:'recoverable')])[:amount]; end
  def test_doubtful; assert_nil calc(assets:[asset(kind:'receivable',recoverability:'delayed')])[:amount]; end
  def test_stock; assert_equal '500.0',calc(assets:[asset(kind:'investment',purpose:'resale',permissible_verified:true,company_zakat_resolved:true,acquired_for_trade:true,market_value:20000)],pools:[pool('trade')])[:amount]; end
  def test_long_stock; assert_equal '500.0',calc(assets:[asset(kind:'investment',purpose:'long_term',permissible_verified:true,company_zakat_resolved:true,underlying_verified:true,dividends_accounted:true,allocation_reviewed:true,pool_kind:'cash',zakatable_underlying_value:20000)])[:amount]; end
  def test_unknown; assert_nil calc(assets:[asset(kind:'crypto')])[:amount]; end
  def test_duplicates; assert_nil calc(assets:[asset,asset])[:amount]; end
  def test_missing_history; assert_nil calc(pools:[pool(history_complete:false)])[:amount]; end
  def test_missing_price; assert_nil calc(prices:{})[:amount]; end
  def test_no_hawl; assert_equal '0.0',calc(pools:[pool(hawl_status:'not_satisfied')])[:amount]; end
  def test_bad_decimal; assert_nil calc(assets:[asset(balance:'NaN')])[:amount]; end
  def test_scope; assert_nil calc(scope_complete:false)[:amount]; end
  def test_allocation; assert_nil calc(allocation_verified:false)[:amount]; end
  def test_prior; assert_nil calc(historical_obligations_resolved:false)[:amount]; end
end
