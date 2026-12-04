require 'minitest/autorun'
require 'tempfile'
require_relative '../../app/services/checkmate_sharia/evidence_service'
class FayzehEvidenceTest < Minitest::Test
  def setup
    @registry = CheckmateSharia::Registry.new
    @service = CheckmateSharia::EvidenceService.new(registry: @registry)
  end
  def test_all_links_resolve
    assert_equal 19, @registry.rules.size
    assert_equal 85, @registry.questions.size
    @registry.rules.each do |r|
      result = @service.lookup(rule_id: r['rule_id'], version: r['version'])
      assert_equal r['question_ids'], result['question_ids']
      result['question_ids'].each { |id| assert_includes @registry.question(id)['rule_ids'], r['rule_id'] }
      result['evidence'].each { |e| assert e['source']['url'].start_with?('https://') }
      refute result['applied_eligible']
    end
  end
  def test_property_context_metadata
    result = @service.lookup(rule_id: 'R11')
    assert_includes result['question_ids'], 'Q-PROP-01'
    assert_includes result['source_ids'], 'IR-PROPERTY'
    assert_equal ['Q-PROP-01'], @registry.questions_for(category: 'property', facts: {}, required_fields: ['property_purpose']).map { |q| q['question_id'] }
    assert_empty @registry.questions_for(category: 'property', facts: {'property_purpose'=>'rental'}, required_fields: ['property_purpose'])
  end
  def test_unknown_rule_and_version
    assert_nil @service.lookup(rule_id: 'invalid')
    assert_nil @service.lookup(rule_id: 'R01', version: 99)
    assert_empty @registry.questions_for_rule('invalid')
  end
  def test_draft_policy_not_eligible
    refute @service.lookup(rule_id: 'R01', policy_id: 'cash_endpoint_v1')['applied_eligible']
    assert_empty @registry.active_policies
  end
  def test_unsourced_safeguard
    result = @service.lookup(rule_id: 'R08')
    assert_equal 'engineering_safeguard', result['kind']
    assert_empty result['evidence']
  end
  def test_invalid_evidence_mapping
    data = JSON.parse(File.read(CheckmateSharia::Registry::DEFAULT_PATH))
    data['rules'][0]['evidence'][0]['source_id']='bogus'
    Tempfile.create('registry') do |f|
      f.write(JSON.generate(data)); f.flush
      assert_raises(CheckmateSharia::Registry::InvalidRegistry) { CheckmateSharia::Registry.new(path: f.path) }
    end
  end
  def test_invalid_question_mapping
    data = JSON.parse(File.read(CheckmateSharia::Registry::DEFAULT_PATH))
    data['rules'][0]['question_ids']=[]
    Tempfile.create('registry') do |f|
      f.write(JSON.generate(data)); f.flush
      assert_raises(CheckmateSharia::Registry::InvalidRegistry) { CheckmateSharia::Registry.new(path: f.path) }
    end
  end
end
