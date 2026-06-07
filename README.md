# GEX Dashboard

Phoenix LiveView dashboard for tracking option gamma exposure from real option-chain data. The app defaults to `SPX`, accepts any symbol, and queries data when you click Load or change expiration selections. It charts:

- Gamma exposure by strike
- Cumulative gamma curve
- Flip point
- Call wall
- Put wall
- Max pain

## Data Sources

The app supports two providers:

- `ibkr`: Interactive Brokers Client Portal Web API through the local Client Portal Gateway.
- `tradier`: Tradier REST API for sandbox delayed data or entitled brokerage data.

IBKR is the default provider. Set `GEX_PROVIDER=tradier` only if you want to use Tradier instead.

Provider market data can be real-time, delayed, frozen, or unavailable depending on the account and subscriptions. Greeks availability depends on the provider response; if Greeks are missing, the dashboard does not invent GEX values.

## Setup

Install dependencies and prepare the local database:

```bash
mix setup
```

## IBKR Setup

Start and log in to the IBKR Client Portal Gateway first. For individual accounts, IBKR's REST API is normally accessed through this local gateway.

Then run:

```bash
export IBKR_BASE_URL="https://localhost:5000/v1/api"
export IBKR_VERIFY_SSL="false"
export IBKR_EXPIRATION_MONTH_LIMIT="3"
export IBKR_STRIKE_SIDE_COUNT="20"
export IBKR_SECDEF_CONCURRENCY="2"
export IBKR_SNAPSHOT_RETRY_DELAY_MS="750"
export IBKR_METADATA_CACHE_TTL_MS="21600000"
export IBKR_ACCOUNTS_CACHE_TTL_MS="60000"
export IBKR_UNDERLYING_QUOTE_CACHE_TTL_MS="5000"
mix phx.server
```

Open [`localhost:4000`](http://localhost:4000).

`IBKR_EXPIRATION_MONTH_LIMIT` caps how many IBKR option month buckets are queried to build the expiration selector. The selector uses actual option contract `maturityDate` values, so SPX weekly/daily expirations appear as consecutive trading dates instead of one synthetic date per month.

For selected expirations, the IBKR adapter resolves the nearest `IBKR_STRIKE_SIDE_COUNT` strikes below and above the current underlying price, requests market-data snapshots, and then keeps only contracts whose absolute delta is between `0.1` and `0.9`. The default is `20`, or about 20 strikes on each side of spot.

`IBKR_SECDEF_CONCURRENCY` controls how many `/iserver/secdef/info` strike metadata requests run at the same time. The default is `2` to improve cold-cache load time without crowding IBKR's Client Portal pacing limit.

`IBKR_SNAPSHOT_RETRY_DELAY_MS` controls a one-time retry when a fresh underlying or option snapshot returns sparse market-data rows. IBKR can initially omit price, Greeks, or OI for a new symbol/conid set while market data warms up; the retry prevents the first Load from rendering an empty dashboard when a second Load would have worked.

IBKR security-definition metadata is cached in ETS to avoid repeatedly resolving the same underlying, strikes, and option contract `conid` values. Market-data snapshots for Greeks/OI are still refreshed on Load. The metadata cache defaults to 6 hours; account preflight defaults to 60 seconds; underlying quote caching defaults to 5 seconds to avoid duplicate spot requests during a single load.

## Tradier Setup

Configure your Tradier token instead:

```bash
export GEX_PROVIDER="tradier"
export TRADIER_TOKEN="your_token"
export TRADIER_BASE_URL="https://sandbox.tradier.com/v1"
```

Start the server:

```bash
mix phx.server
```

Open [`localhost:4000`](http://localhost:4000).

## Notes

- IBKR live options data requires the relevant IBKR market-data subscriptions and permissions for the option contracts and underlying.
- IBKR field `6509` reports whether returned data is real-time, delayed, frozen, or not subscribed.
- IBKR Client Portal Gateway commonly uses a local self-signed certificate, so `IBKR_VERIFY_SSL=false` is the local-development default.
- `TRADIER_BASE_URL` can be changed to `https://api.tradier.com/v1` for a brokerage account with the proper market-data entitlement.
- Sandbox options data is delayed by the industry-standard 15 minutes.
- `SPX` is the default symbol, but provider entitlement and symbol support determine what data can be returned.

## Provider References

- IBKR Client Portal Web API v1: https://www.interactivebrokers.com/campus/ibkr-api-page/cpapi-v1/
- IBKR Web API docs: https://www.interactivebrokers.com/campus/ibkr-api-page/webapi-doc/
- Tradier Market Data: https://docs.tradier.com/docs/market-data
