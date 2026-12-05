options = Rails.application.config.x.zakat_metal_prices
{
  refresh_interval: [ "ZAKAT_METAL_REFRESH_INTERVAL", 300 ],
  max_age: [ "ZAKAT_METAL_MAX_AGE", 10_800 ],
  max_attempts: [ "ZAKAT_METAL_MAX_ATTEMPTS", 3 ],
  request_timeout: [ "ZAKAT_METAL_REQUEST_TIMEOUT", 3 ],
  initial_retry_delay: [ "ZAKAT_METAL_INITIAL_RETRY_DELAY", 1 ],
  backoff_multiplier: [ "ZAKAT_METAL_BACKOFF_MULTIPLIER", 2 ]
}.each do |key, (variable, default)|
  value = Float(ENV.fetch(variable, default))
  raise ArgumentError, "#{variable} must be finite and positive" unless value.finite? && value.positive?

  options[key] = value
end
raise ArgumentError, "ZAKAT_METAL_REFRESH_INTERVAL must be at least 30 seconds" if options.refresh_interval < 30
unless options.max_attempts.between?(1, 3) && options.max_attempts == options.max_attempts.to_i
  raise ArgumentError, "ZAKAT_METAL_MAX_ATTEMPTS must be an integer between 1 and 3"
end
options.max_attempts = options.max_attempts.to_i
