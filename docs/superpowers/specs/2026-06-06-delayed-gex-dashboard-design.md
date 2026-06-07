# Delayed GEX Dashboard Design

## Goal

Build a Phoenix/Elixir website that tracks real option-chain data on a delayed basis and presents gamma exposure levels for an entered symbol, defaulting to `SPX`.

## Data Source

The first provider is Tradier because its official API supports option expirations and option chains. Tradier documents real-time data for brokerage account holders and delayed data for sandbox access. The application requires a user-provided bearer token and uses provider configuration to choose sandbox or brokerage base URL.

The app will not scrape unofficial websites. If the provider cannot return a symbol, expiration, quote, chain, or Greeks, the UI shows a clear provider error and leaves the last successful result visible when available.

## Metrics

The dashboard computes:

- Net gamma exposure by strike.
- Gamma exposure curve across strikes.
- Flip point where cumulative or net gamma crosses zero.
- Call wall from the strike with the largest call open interest.
- Put wall from the strike with the largest put open interest.
- Max pain from the strike minimizing total option-holder intrinsic value at expiration.

Gamma exposure uses each contract's gamma, open interest, strike, underlying reference price, and contract size. When provider Greeks are unavailable, the app marks GEX and flip point as unavailable instead of inventing values.

## User Experience

The default layout is a trading-desk dashboard:

- Symbol input in the header, defaulted to `SPX`.
- Provider mode/status and data delay label.
- Metric cards for spot/reference price, flip point, call wall, put wall, and max pain.
- Main chart with signed gamma exposure bars, net/cumulative gamma curve, spot marker, flip marker, wall markers, and max-pain marker.
- Expiration selector with a near-term default.
- Strike table below the chart for auditability.

The page updates automatically by polling the provider on an interval. It should feel real-time from the app perspective while clearly labeling data as delayed when using sandbox or delayed feeds.

## Architecture

Use a Phoenix LiveView application. Keep provider I/O, metric calculations, and presentation separate:

- A provider behavior describes how to fetch expirations and option chains.
- A Tradier adapter implements the behavior with Req.
- A GEX calculator transforms normalized option contracts into metrics and chart rows.
- A LiveView owns UI state, polling, refresh, symbol input, expiration choice, and error display.

The adapter boundary should make it straightforward to add Polygon, ThetaData, or another provider later.

## Testing

Unit-test the GEX calculator with deterministic option-chain fixtures. Unit-test the provider adapter against mocked HTTP responses where possible. LiveView tests cover initial render, symbol submit, provider error display, and metric rendering from a stubbed provider.

## References

- Tradier Market Data: https://docs.tradier.com/docs/market-data
- Tradier Option Chains: https://docs.tradier.com/reference/brokerage-api-markets-get-options-chains
- Tradier Option Expirations: https://docs.tradier.com/reference/brokerage-api-markets-get-options-expirations
