# Checkmate metal prices

`Zakat::MetalPriceService` owns provider requests and price validation. The
`Zakats::Calculator` receives independent gold and silver results; its existing
asset rules, Nisab weights, Hawl logic and rate are unchanged.

## Provider and storage

The backend calls `https://api.gold-api.com/price/XAU` and `/price/XAG`.
The [provider contract](https://gold-api.com/llms.txt) specifies USD as the
default quote currency, troy ounces for these metals, and UTC `updatedAt`.
The adapter requires USD and the expected symbol, validates finite positive
numeric JSON prices and strictly fresh, nonfuture timestamps, and uses
`BigDecimal` with exactly 31.1034768 grams per troy ounce.

`Zakat::MetalPriceStore` reuses Sidekiq's Redis connection (including the
existing Sentinel configuration), independently of the process-local or disabled
Rails cache. Each symbol has its own quote, refresh deadline and lock. Token-
checked Lua writes/releases fence out workers whose bounded lock lease expired.
Older responses never replace newer quotes; equally recent responses may update
them. Original source timestamps are preserved on every read/failure. Refresh
deadlines align to interval boundaries, with a minimum 30-second provider
cooldown, so request duration cannot make a five-minute cron tick get skipped.

`call("XAU")` reads only the shared cache. `refresh("XAU")` is the background
retrieval path. It applies at most three HTTP attempts, a total wall-clock timeout
per attempt, and exponential delays of 1 and 2 seconds plus 0–25% jitter by
default. Only transport errors, HTTP 408/425/429 and 5xx are retried. Invalid
payloads and permanent 4xx fail immediately. Both delta-seconds and HTTP-date
`Retry-After` headers are respected. Long delays defer subsequent jobs instead
of blocking a worker; exhausted failures apply a 30-second minimum cooldown.

The cache result is usable only when `0 <= now - updatedAt < max_age`. There
is no weekend exception, fabricated fallback, zero price or renewal on reads.
A 2h59m quote remains usable at the default settings; exactly 3h does not.
Failures, retries, old/expired prices, successful refreshes, and cache fallback
are recorded through `DebugLogEntry` under `zakat_metal_prices`.

## Configuration

Set these environment variables before starting web/Sidekiq processes. Durations
are seconds. Defaults are centralized in `config/initializers/zakat_metal_prices.rb`:

- `ZAKAT_METAL_REFRESH_INTERVAL=300`
- `ZAKAT_METAL_MAX_AGE=10800`
- `ZAKAT_METAL_MAX_ATTEMPTS=3` (integer 1–3)
- `ZAKAT_METAL_REQUEST_TIMEOUT=3`
- `ZAKAT_METAL_INITIAL_RETRY_DELAY=1`
- `ZAKAT_METAL_BACKOFF_MULTIPLIER=2`

All values must be finite and positive. Refresh intervals must be at least 30
seconds to respect provider polling guidance. The default is a five-minute
Sidekiq cron. Nonstandard intervals use a 30-second cron tick plus the shared
per-symbol deadline, so actual refresh can be up to one cron poll later.
A long `Retry-After` can defer a refresh beyond its normal interval.

## Engine integration

The application already wires `Zakat::CalculationSession#prices` into
`Zakats::Calculator.new(..., prices: prices)`. The hash keys are `"gold"` and
`"silver"`; each value is a `MetalPriceService::Result` with:

- `symbol`, `price_per_troy_ounce`, `price_per_gram`, `currency`, `unit`, `source`
- `status`: `live`, `cached`, `manual`, `unavailable`
- `timestamp` (the original source time), `age_seconds`, `usable?`, `error`

`error` contains a machine-readable `code` and the requested recovery message.
Unusable results have nil amounts. `live` is returned by a successful refresh;
subsequent reads report `cached`. A selected unavailable metal blocks completion,
while the alternate available metal can still be selected on the report page.
Currency conversion uses existing `Money#exchange_to` for each metal independently.

Manual prices require an amount, supported ISO currency, and `gram` or
`troy_ounce`. They are kept in the authenticated server-side Session data under
an effective-user-specific calculation key, have their original entry timestamp,
and expire under the same age policy. Starting a new calculation clears them.
Browser refreshes and later sessions cannot renew or inherit these prices.

The **Save completed assessment** action persists `Zakat::Assessment` with exact
metal amounts, currencies, source times, provenance, converted thresholds,
account amounts/rules, answers, Hawl state, total and due. These are snapshots,
not references to mutable caches or current exchange rates. Updates are refused;
normal user/family deletion still removes their private assessment records.
Historical records are accessible through `user.zakat_assessments`; there is no
separate assessment-history UI in this change.

## Activation and tests

Apply the new database migration before using the updated application:

```sh
bin/rails db:migrate
```

Restart the Sidekiq worker through the normal deployment/development process.
Its startup hook registers `ZakatMetalPriceScheduler` and enqueues an initial
refresh. Ensure Redis is reachable and the worker consumes the `scheduled` queue.
The retry button queues another refresh; reload after the worker completes it.
No API calls or keys run in the browser. A missing worker/cache produces the
recovery UI, never a fabricated assessment.

For tests, use the project Ruby version and the configured test database/Redis:

```sh
DISABLE_PARALLELIZATION=true bin/rails test test/models/zakat test/models/zakats test/controllers/zakats_controller_test.rb test/jobs/zakat
```

HTTP is mocked with WebMock. Redis tests use unique per-test keys (no global
flush), including a real distributed-lock concurrency test. Apply the migration and restart the worker separately in every environment
where this feature is deployed.
