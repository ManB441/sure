require 'minitest/autorun'
require_relative '../../app/services/checkmate_sharia/registry'
require_relative '../../app/services/checkmate_sharia/evidence_service'
require_relative '../../app/services/checkmate_sharia/search_service'
require_relative '../../app/services/checkmate_sharia/context_service'

class CheckmateShariaSearchFixtureRegistry
  def initialize
    first = {
      'rule_id' => 'R01', 'version' => 1, 'category' => 'fixture', 'kind' => 'religious_candidate',
      'review_status' => 'draft', 'source_ids' => ['SRC'], 'keywords_en' => %w[rental property],
      'keywords_ar' => [], 'evidence' => []
    }
    second = first.merge('rule_id' => 'R02', 'keywords_en' => ['rental property'])
    @rules = [first, first.dup, second]
  end

  def rules = @rules
  def rule_categories = ['fixture']
  def source(id) = id == 'SRC' ? { 'institution' => 'Example College', 'section' => 'Property Rules' } : nil
  def policy(id) = id == 'fixture_policy' ? { 'rule_versions' => { 'R01' => 1, 'R02' => 1 } } : nil
end

class CheckmateShariaTest < Minitest::Test
  def setup
    @registry=CheckmateSharia::Registry.new
    @search=CheckmateSharia::SearchService.new(registry:@registry)
    @evidence=CheckmateSharia::EvidenceService.new(registry:@registry)
  end
  def ids(q, **filters) = @search.search(query:q, **filters).map { |r| r['rule_id'] }
  def test_registry
    assert_equal 19,@registry.rules.size
    assert_equal 2,@registry.policies.size
    assert_raises(FrozenError) { @registry.rule('R01')['executable']=true }
  end
  def test_policy_blocked
    @registry.policies.each { |p| assert_raises(CheckmateSharia::Registry::InactivePolicy) { @registry.active_policy!(p['policy_id']) } }
  end
  def test_evidence
    e=@evidence.lookup(rule_id:'R01',policy_id:'cash_endpoint_v1')
    assert_equal 4,e['evidence'].size
    assert_equal 3,e['evidence'].map { |item| item['source']['institution'] }.uniq.size
    refute e['applied_eligible']
    assert_nil @evidence.lookup(rule_id:'R01',version:2)
    assert_nil @evidence.lookup(rule_id:'missing')
  end
  def test_search_and_or_not
    assert_equal ['R01'],ids('nisab AND threshold',category:'nisab')
    assert_equal (ids('cash')|ids('bullion')).sort,ids('cash OR bullion').sort
    assert_equal (ids('cash')-ids('bullion')).sort,ids('cash AND NOT bullion').sort
  end
  def test_nested_boolean_expressions_and_mixed_language_terms
    assert_includes ids('((gold OR silver) AND (nisab OR threshold))'),'R01'
    assert_includes ids('الذهب AND gold'),'R01'
    assert_includes ids('cash AND NOT bullion'), 'R03'
  end
  def test_precedence
    assert_equal (ids('cash')|(ids('gold')&ids('silver'))).sort,ids('cash OR gold AND silver').sort
    assert_equal ((ids('cash')|ids('gold'))&ids('silver')).sort,ids('(cash OR gold) AND silver').sort
  end
  def test_phrase_arabic_filters
    assert_includes ids('"dated price"'),'R01'
    assert_includes ids('"نصاب الذهب"'),'R01'
    assert_includes ids('الذَّهَب'),'R01'
    assert_equal ['R01'],ids('nisab',category:'nisab',source_id:'ZC',policy_id:'cash_endpoint_v1')
    assert_empty ids('unmatchableword123')
  end
  def test_arabic_normalization_preserves_supported_variants
    assert_equal CheckmateSharia::SearchService.normalize('الذهب'),CheckmateSharia::SearchService.normalize('الذَّهَب')
    assert_equal CheckmateSharia::SearchService.normalize('انفاق'),CheckmateSharia::SearchService.normalize('إِنفاق')
    assert_equal CheckmateSharia::SearchService.normalize('الى'),CheckmateSharia::SearchService.normalize('إِلَىٰ')
  end
  def test_exact_phrase_is_contiguous_and_results_are_unique
    service=CheckmateSharia::SearchService.new(registry:CheckmateShariaSearchFixtureRegistry.new)
    assert_equal %w[R01 R02],service.search(query:'rental AND property').map { |rule| rule['rule_id'] }
    phrase_results=service.search(query:'"rental property"')
    assert_equal ['R02'],phrase_results.map { |rule| rule['rule_id'] }
    assert_equal ['SRC'],phrase_results.first['source_ids']
    assert_equal %w[R01 R02],service.search(query:'college',source_id:'SRC').map { |rule| rule['rule_id'] }
  end
  def test_searches_existing_source_and_comparison_metadata
    assert_includes ids('Zaytuna College',category:'nisab'),'R01'
    assert_includes ids('disputed_conditions'),'R02'
  end
  def test_bad_queries
    ['cash AND','AND cash','OR gold','(cash','cash)','"cash','cash OR OR gold','cash AND (silver OR)','()','NOT','x '*81,'x'*513,
     'gold XOR silver','gold NEAR silver','gold && silver','goldabc&&silver','gold || silver','gold ! silver','gold!silver','gold^silver','"   "','"rental\\"'].each do |q|
      assert_raises(CheckmateSharia::SearchService::InvalidQuery,q) { ids(q) }
    end
    assert_raises(CheckmateSharia::SearchService::InvalidQuery) { ids('cash',source_id:'bogus') }
    assert_raises(CheckmateSharia::SearchService::InvalidQuery) { ids('cash',category:'invented') }
    assert_raises(CheckmateSharia::SearchService::InvalidQuery) { ids('cash',policy_id:'invented') }
    invalid_encoding = [0xFF].pack('C').force_encoding('UTF-8')
    assert_raises(CheckmateSharia::SearchService::InvalidQuery) { @search.search(query: invalid_encoding) }
    assert_raises(CheckmateSharia::SearchService::InvalidQuery) { @search.search(query: nil) }
  end
  def test_empty_query_filters_and_deterministic_results
    first=@search.search(query:'',category:'liabilities').map { |r| r['rule_id'] }
    assert_equal first,@search.search(query:'',category:'liabilities').map { |r| r['rule_id'] }
    assert_equal ['R04'],first
    assert_empty @search.search(query:'',source_id:'ZC',category:'crypto')
    assert_equal @registry.rules.map { |r| r['rule_id'] }.uniq.sort,@search.search(query:'   ').map { |r| r['rule_id'] }
  end
  def test_no_sql_evaluation
    assert_empty ids("' OR 1=1 --")
  end
  def test_adaptive_questions
    fields=%w[property_purpose rental_income_recorded unrecorded_rent ownership_percentage]
    q=->(facts) { @registry.questions_for(category:'property',facts:facts,required_fields:fields).map { |x| x['question_id'] } }
    assert_equal ['Q-PROP-01'],q.call({})
    assert_equal ['Q-PROP-04'],q.call({'property_purpose'=>'rental'})
    assert_equal ['Q-PROP-04A'],q.call({'property_purpose'=>'rental','rental_income_recorded'=>'not_recorded'})
    assert_empty q.call({'property_purpose'=>'primary_residence'})
    assert_includes q.call({'property_purpose'=>'primary_residence','ownership'=>'joint'}),'Q-OWN-02'
  end
  def test_known_zero_not_missing
    q=@registry.questions_for(category:'cash',facts:{'interest_amount'=>0,'interest_status'=>'contains_interest'},required_fields:['interest_amount'])
    assert_empty q
  end
end

require_relative '../../app/services/checkmate_sharia/answer_validator'
class CheckmateShariaAnswerTest < Minitest::Test
  def setup
    @v=CheckmateSharia::AnswerValidator.new
    @r=CheckmateSharia::Registry.new
  end
  def valid(id,value) = @v.validate!(question_id:id,answer:value)
  def invalid(id,value)
    assert_raises(CheckmateSharia::AnswerValidator::InvalidAnswer) { valid(id,value) }
  end
  def test_multi_select
    assert_equal %w[cash metal],valid('Q-EXT-01',%w[cash metal])
    invalid('Q-EXT-01',%w[none cash]); invalid('Q-EXT-01',[]); invalid('Q-EXT-01',%w[cash cash])
    invalid('Q-EXT-03',%w[unknown loan])
  end
  def test_decimal
    assert_equal 0,valid('Q-OWN-02',0)
    assert_equal '100',valid('Q-OWN-02','100')
    invalid('Q-OWN-02',101); invalid('Q-OWN-02',-1); invalid('Q-OWN-02','NaN')
  end
  def test_dates
    assert_equal '2026-12-04',valid('Q-GEN-03','2026-12-04')
    invalid('Q-GEN-03','2026-02-30'); invalid('Q-GEN-03','yesterday')
  end
  def test_composite
    assert_equal({'quantity'=>'10','unit'=>'gram'},valid('Q-METAL-03',{'quantity'=>'10','unit'=>'gram'}))
    invalid('Q-METAL-03',{'quantity'=>-2}); invalid('Q-METAL-03',{'unexpected'=>1}); invalid('Q-METAL-03',{})
  end
  def test_unknown_and_invalid_choice
    assert_equal 'unknown',valid('Q-PROP-01','unknown')
    invalid('Q-PROP-01','invented'); invalid('missing','unknown')
  end
  def test_empty_is_missing
    q=@r.questions_for(category:'general',scope:'assessment',facts:{'external_asset_status'=>[]},required_fields:['external_asset_status'])
    # external questions are classified as external_assets rather than general
    q=@r.questions_for(category:@r.question('Q-EXT-01')['category'],scope:@r.question('Q-EXT-01')['scope'],facts:{'external_asset_status'=>[]},required_fields:['external_asset_status'])
    assert_includes q.map{|x|x['question_id']},'Q-EXT-01'
  end
end

require_relative '../../app/services/checkmate_sharia/policy_readiness'
require 'tempfile'
class CheckmateShariaV3Test < Minitest::Test
  def setup
    @r=CheckmateSharia::Registry.new
  end
  def test_external_followup
    q=->(v){ @r.questions_for(category:'general',scope:'assessment',facts:{'external_asset_status'=>v},required_fields:['external_asset_details']) }
    assert_empty q.call(['none'])
    assert_empty q.call(['unknown'])
    assert_equal ['Q-EXT-02'],q.call(['cash','metal']).map{|x|x['question_id']}
  end
  def test_no_active_policies
    assert_empty @r.active_policies
    assert_equal 85,@r.questions.size
  end
  def test_version_mapping_rejected
    data=JSON.parse(File.read(CheckmateSharia::Registry::DEFAULT_PATH));data['profiles'][0]['rule_versions']['R01']=99
    Tempfile.create('registry') do |f|
      f.write(JSON.generate(data)); f.flush
      assert_raises(CheckmateSharia::Registry::InvalidRegistry){CheckmateSharia::Registry.new(path:f.path)}
    end
  end
  def test_activation_requires_review_evidence
    data=JSON.parse(File.read(CheckmateSharia::Registry::DEFAULT_PATH));p=data['profiles'][0];p['status']='active';p['executable']=true
    data['rules'].select{|r|p['rule_ids'].include?(r['rule_id'])}.each{|r|r['review_status']='reviewed';r['executable']=true}
    Tempfile.create('registry') do |f|
      f.write(JSON.generate(data));f.flush
      r=CheckmateSharia::Registry.new(path:f.path)
      assert_raises(CheckmateSharia::Registry::InactivePolicy){r.active_policy!(p['policy_id'])}
      refute CheckmateSharia::EvidenceService.new(registry:r).lookup(rule_id:'R01',policy_id:p['policy_id'])['applied_eligible']
    end
  end
  def test_preflight
    s=CheckmateSharia::PolicyReadiness.new(registry:@r)
    result=s.check(policy_id:'cash_endpoint_v1',assessment:{},assets:[{'category'=>'gold'}],liabilities:[{}])
    assert_equal 'incomplete',result['status']
    %w[policy_not_active verified_history verified_dated_prices liabilities_unresolved asset_0_outside_scope].each{|b|assert_includes result['blockers'],b}
    assert_equal 'unsupported',s.check(policy_id:'invented',assessment:{},assets:[],liabilities:[])['status']
  end
end

class CheckmateShariaV4Test < Minitest::Test
  def setup
    @r=CheckmateSharia::Registry.new
  end
  def test_no_default_or_school_requirement
    assert_nil @r.methodology_strategy['default_policy_id']
    refute @r.methodology_strategy['mandatory_madhhab_selection']
    assert @r.policies.all? { |p| p['default']==false && p['release_priority']=='unranked_candidate' }
    assert_empty @r.active_policies
  end
  def test_guided_is_not_policy
    q=@r.question('Q-GEN-01')
    assert_equal %w[guided compare unknown], q['options'].map { |o| o['value'] }
    assert_nil @r.policy('guided')
    assert_raises(CheckmateSharia::Registry::InactivePolicy) { @r.active_policy!('guided') }
  end
  def test_research_disposition_does_not_activate
    assert_equal 'shared_principle', @r.rule('R03')['comparison_status']
    assert_equal 'disputed_conditions', @r.rule('R02')['comparison_status']
    assert @r.rules.none? { |r| r['executable'] }
    result=CheckmateSharia::EvidenceService.new(registry:@r).lookup(rule_id:'R03')
    assert_equal 'shared_principle',result['comparison_status']
    refute result['applied_eligible']
  end
  def test_questionnaire_defaults_are_not_policy_defaults
    refute_includes @r.question('Q-GEN-02')['options'].map { |o| o['value'] },'policy_default'
    assert @r.questions.all? { |question| %w[asset liability assessment].include?(question['scope']) }
  end
  def test_evidence_exposes_backend_metadata_without_authorizing_calculation
    result=CheckmateSharia::EvidenceService.new(registry:@r).lookup(rule_id:'R11')
    %w[kind calculation_method required_inputs parameters source_ids question_mappings].each { |key| assert result.key?(key),key }
    assert_equal false,result['calculation_authorized']
    assert_equal 'Q-PROP-01',result['question_mappings'].find { |q| q['question_id']=='Q-PROP-01' }['question_id']
  end
  def test_context_service_returns_integrated_contract_and_missing_questions
    service=CheckmateSharia::ContextService.new(registry:@r)
    result=service.retrieve(category:'property',facts:{'property_purpose'=>'unknown'},required_fields:%w[property_purpose rental_income_recorded])
    assert_equal 1,result['contract_version']
    assert_equal 'missing_information',result['status']
    assert_equal %w[property_purpose rental_income_recorded],result['missing_fields']
    assert_includes result['candidate_rule_ids'],'R11'
    search = CheckmateSharia::SearchService.new(registry: @r)
    assert_includes search.search(query: '', category: 'property').map { |rule| rule['rule_id'] }, result['candidate_rule_ids'].first
    assert_includes result['questions'].map { |q| q['question_id'] },'Q-PROP-01'
    assert result['evidence'].all? { |e| e['calculation_authorized']==false }
    assert_equal false,result['calculation_authorized']
    refute result.key?('facts')
  end
  def test_context_service_external_assessment_mapping_and_invalid_context
    service=CheckmateSharia::ContextService.new(registry:@r)
    result=service.retrieve(category:'external_assets',question_category:'general',scope:'assessment',facts:{},required_fields:['external_asset_status'])
    assert_includes result['candidate_rule_ids'],'R07'
    assert_includes result['questions'].map { |q| q['question_id'] },'Q-EXT-01'
    assert_raises(CheckmateSharia::ContextService::InvalidContext) do
      service.retrieve(category:'unknown',facts:{},required_fields:[])
    end
  end
end
