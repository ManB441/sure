class ZakatMetalPriceScheduler
  def self.sync!
    interval = Rails.configuration.x.zakat_metal_prices.refresh_interval
    minutes = interval / 60
    # Standard whole-hour divisors can use a direct cron expression. Other
    # intervals use a 30-second tick; the shared per-metal cooldown decides
    # when retrieval is due (at most 30 seconds after the requested interval).
    cron = if minutes >= 1 && minutes == minutes.to_i && (60 % minutes).zero?
      "*/#{minutes.to_i} * * * *"
    else
      "*/30 * * * * *"
    end
    job = Sidekiq::Cron::Job.create(name: "refresh_zakat_metal_prices", cron: cron,
                                  class: "Zakat::RefreshMetalPricesJob", active_job: true, queue: "scheduled",
                                  description: "Refresh shared gold and silver Zakat prices")
    raise "Could not register Zakat metal price schedule" unless job

    job
  end
end
