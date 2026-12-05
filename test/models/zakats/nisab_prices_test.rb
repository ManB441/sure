require "test_helper"

class Zakats::NisabPricesTest < ActiveSupport::TestCase
  test "adapts the independent metal results without performing retrieval itself" do
    service = mock
    service.expects(:call).with("XAU").returns(:gold)
    service.expects(:call).with("XAG").returns(:silver)
    assert_equal({ "gold" => :gold, "silver" => :silver }, Zakats::NisabPrices.new(service: service).call)
  end
end
