module Zakats
  # Calculation-facing adapter. Price retrieval is owned by Zakat::MetalPriceService.
  class NisabPrices
    def initialize(service: Zakat::MetalPriceService.new)
      @service = service
    end

    def call
      { "gold" => @service.call("XAU"), "silver" => @service.call("XAG") }
    end
  end
end
