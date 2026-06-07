# Delayed GEX Dashboard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a Phoenix LiveView website that uses real delayed Tradier option-chain data to track SPX/default-symbol gamma exposure, flip point, call wall, put wall, max pain, and the gamma curve.

**Architecture:** Generate a Phoenix LiveView app in the workspace, then split the GEX domain into provider, normalized option-chain, calculator, and LiveView presentation layers. Tradier is the first provider via official REST endpoints, with a behavior so other data providers can be added later.

**Tech Stack:** Elixir 1.19, Phoenix 1.8, Phoenix LiveView, Req HTTP client, Phoenix.PubSub, ExUnit, Phoenix.LiveViewTest.

---

## File Structure

- `mix.exs`: Phoenix application dependencies and aliases.
- `config/runtime.exs`: Tradier token, base URL, poll interval, and provider module configuration.
- `lib/gex/application.ex`: supervision tree.
- `lib/gex/market_data/provider.ex`: provider behavior.
- `lib/gex/market_data/option_contract.ex`: normalized option contract struct.
- `lib/gex/market_data/tradier.ex`: Tradier REST adapter.
- `lib/gex/gamma/calculator.ex`: pure functions for gamma metrics, walls, max pain, and chart rows.
- `lib/gex_web/live/dashboard_live.ex`: LiveView state, polling, provider calls, and rendering.
- `lib/gex_web/components/core_components.ex`: generated Phoenix components plus local UI helpers if needed.
- `test/gex/gamma/calculator_test.exs`: calculator unit tests.
- `test/gex/market_data/tradier_test.exs`: adapter parsing tests.
- `test/gex_web/live/dashboard_live_test.exs`: LiveView behavior tests with a stub provider.
- `README.md`: setup and provider token instructions.

## Task 1: Scaffold Phoenix App

**Files:**
- Create: generated Phoenix app files in `/var/home/lihao/gex`
- Modify: `.gitignore`

- [ ] **Step 1: Generate Phoenix**

Run:

```bash
mix phx.new . --app gex --module Gex --database sqlite3 --install
```

Expected: Phoenix creates `lib/`, `config/`, `test/`, `assets/`, `priv/`, and `mix.exs`. If prompted about installing dependencies, answer yes.

- [ ] **Step 2: Verify default app compiles**

Run:

```bash
mix test
```

Expected: generated tests pass.

- [ ] **Step 3: Add local brainstorm artifact ignore**

Append this exact line to `.gitignore` if it is not present:

```gitignore
.superpowers/
```

- [ ] **Step 4: Commit if git is writable**

Run:

```bash
git add .
git commit -m "chore: scaffold Phoenix LiveView app"
```

Expected: commit succeeds if the workspace is a normal git repository. If `git` reports this is not a repository, skip commit and continue.

## Task 2: Define Market Data Contracts

**Files:**
- Create: `lib/gex/market_data/provider.ex`
- Create: `lib/gex/market_data/option_contract.ex`
- Test: `test/gex/gamma/calculator_test.exs`

- [ ] **Step 1: Write failing calculator shape test**

Create `test/gex/gamma/calculator_test.exs`:

```elixir
defmodule Gex.Gamma.CalculatorTest do
  use ExUnit.Case, async: true

  alias Gex.Gamma.Calculator
  alias Gex.MarketData.OptionContract

  test "summarizes walls, max pain, flip point, and chart rows from normalized contracts" do
    contracts = [
      %OptionContract{type: :call, strike: 5400.0, open_interest: 100, gamma: 0.010, underlying_price: 5425.0, contract_size: 100},
      %OptionContract{type: :call, strike: 5450.0, open_interest: 300, gamma: 0.020, underlying_price: 5425.0, contract_size: 100},
      %OptionContract{type: :put, strike: 5400.0, open_interest: 250, gamma: 0.015, underlying_price: 5425.0, contract_size: 100},
      %OptionContract{type: :put, strike: 5350.0, open_interest: 400, gamma: 0.012, underlying_price: 5425.0, contract_size: 100}
    ]

    result = Calculator.summarize(contracts)

    assert result.call_wall == 5450.0
    assert result.put_wall == 5350.0
    assert result.max_pain == 5400.0
    assert is_number(result.flip_point)
    assert Enum.map(result.rows, & &1.strike) == [5350.0, 5400.0, 5450.0]
    assert Enum.any?(result.rows, &(&1.net_gex != 0))
  end
end
```

- [ ] **Step 2: Run test to verify it fails**

Run:

```bash
mix test test/gex/gamma/calculator_test.exs
```

Expected: fail because `Gex.Gamma.Calculator` and `Gex.MarketData.OptionContract` do not exist.

- [ ] **Step 3: Add normalized contract struct**

Create `lib/gex/market_data/option_contract.ex`:

```elixir
defmodule Gex.MarketData.OptionContract do
  @moduledoc "Normalized option contract fields used by GEX calculations."

  @enforce_keys [:type, :strike, :open_interest, :gamma, :underlying_price, :contract_size]
  defstruct [:type, :strike, :open_interest, :gamma, :underlying_price, :contract_size, :expiration, :symbol, :bid, :ask, :last]
end
```

- [ ] **Step 4: Add provider behavior**

Create `lib/gex/market_data/provider.ex`:

```elixir
defmodule Gex.MarketData.Provider do
  @moduledoc "Behavior for option-chain data providers."

  @callback expirations(symbol :: String.t()) :: {:ok, [Date.t()]} | {:error, term()}
  @callback chain(symbol :: String.t(), expiration :: Date.t()) ::
              {:ok, [Gex.MarketData.OptionContract.t()]} | {:error, term()}
end
```

- [ ] **Step 5: Commit if git is writable**

Run:

```bash
git add lib/gex/market_data test/gex/gamma/calculator_test.exs
git commit -m "feat: define market data contracts"
```

Expected: commit succeeds if possible; otherwise continue.

## Task 3: Implement GEX Calculator

**Files:**
- Create: `lib/gex/gamma/calculator.ex`
- Test: `test/gex/gamma/calculator_test.exs`

- [ ] **Step 1: Implement calculator**

Create `lib/gex/gamma/calculator.ex`:

```elixir
defmodule Gex.Gamma.Calculator do
  @moduledoc "Calculates gamma exposure levels from normalized option contracts."

  def summarize(contracts) when is_list(contracts) do
    rows =
      contracts
      |> Enum.group_by(& &1.strike)
      |> Enum.map(fn {strike, strike_contracts} ->
        call_oi = oi_for(strike_contracts, :call)
        put_oi = oi_for(strike_contracts, :put)
        call_gex = gex_for(strike_contracts, :call)
        put_gex = -gex_for(strike_contracts, :put)

        %{
          strike: strike,
          call_open_interest: call_oi,
          put_open_interest: put_oi,
          call_gex: call_gex,
          put_gex: put_gex,
          net_gex: call_gex + put_gex
        }
      end)
      |> Enum.sort_by(& &1.strike)
      |> add_cumulative_gex()

    %{
      rows: rows,
      spot: spot(contracts),
      call_wall: wall(contracts, :call),
      put_wall: wall(contracts, :put),
      max_pain: max_pain(contracts),
      flip_point: flip_point(rows),
      total_gex: Enum.reduce(rows, 0.0, &(&1.net_gex + &2))
    }
  end

  defp oi_for(contracts, type) do
    contracts
    |> Enum.filter(&(&1.type == type))
    |> Enum.reduce(0, &((&1.open_interest || 0) + &2))
  end

  defp gex_for(contracts, type) do
    contracts
    |> Enum.filter(&(&1.type == type))
    |> Enum.reduce(0.0, fn contract, total ->
      total + contract.gamma * contract.open_interest * contract.contract_size * contract.underlying_price * contract.underlying_price * 0.01
    end)
  end

  defp add_cumulative_gex(rows) do
    {rows, _total} =
      Enum.map_reduce(rows, 0.0, fn row, total ->
        cumulative = total + row.net_gex
        {Map.put(row, :cumulative_gex, cumulative), cumulative}
      end)

    rows
  end

  defp spot([first | _]), do: first.underlying_price
  defp spot([]), do: nil

  defp wall(contracts, type) do
    contracts
    |> Enum.filter(&(&1.type == type))
    |> Enum.max_by(&(&1.open_interest || 0), fn -> nil end)
    |> case do
      nil -> nil
      contract -> contract.strike
    end
  end

  defp max_pain(contracts) do
    strikes = contracts |> Enum.map(& &1.strike) |> Enum.uniq()

    strikes
    |> Enum.map(fn settlement ->
      pain =
        Enum.reduce(contracts, 0.0, fn contract, total ->
          intrinsic =
            case contract.type do
              :call -> max(settlement - contract.strike, 0.0)
              :put -> max(contract.strike - settlement, 0.0)
            end

          total + intrinsic * contract.open_interest * contract.contract_size
        end)

      {settlement, pain}
    end)
    |> Enum.min_by(fn {_strike, pain} -> pain end, fn -> {nil, nil} end)
    |> elem(0)
  end

  defp flip_point([]), do: nil
  defp flip_point([row | rows]), do: find_flip(rows, row)

  defp find_flip([], row), do: row.strike

  defp find_flip([row | rest], prev) do
    cond do
      prev.cumulative_gex == 0.0 ->
        prev.strike

      signs_differ?(prev.cumulative_gex, row.cumulative_gex) ->
        interpolate(prev, row)

      true ->
        find_flip(rest, row)
    end
  end

  defp signs_differ?(a, b), do: (a < 0 and b > 0) or (a > 0 and b < 0)

  defp interpolate(prev, row) do
    distance = row.strike - prev.strike
    ratio = abs(prev.cumulative_gex) / (abs(prev.cumulative_gex) + abs(row.cumulative_gex))
    prev.strike + distance * ratio
  end
end
```

- [ ] **Step 2: Run calculator test**

Run:

```bash
mix test test/gex/gamma/calculator_test.exs
```

Expected: pass.

- [ ] **Step 3: Commit if git is writable**

Run:

```bash
git add lib/gex/gamma/calculator.ex test/gex/gamma/calculator_test.exs
git commit -m "feat: calculate gamma exposure metrics"
```

Expected: commit succeeds if possible; otherwise continue.

## Task 4: Implement Tradier Adapter

**Files:**
- Modify: `mix.exs`
- Modify: `config/runtime.exs`
- Create: `lib/gex/market_data/tradier.ex`
- Test: `test/gex/market_data/tradier_test.exs`

- [ ] **Step 1: Add Req dependency**

In `mix.exs`, add Req to deps:

```elixir
{:req, "~> 0.5"}
```

Run:

```bash
mix deps.get
```

Expected: dependency is fetched.

- [ ] **Step 2: Configure Tradier**

Add to `config/runtime.exs`:

```elixir
config :gex, :market_data_provider, Gex.MarketData.Tradier

config :gex, Gex.MarketData.Tradier,
  token: System.get_env("TRADIER_TOKEN"),
  base_url: System.get_env("TRADIER_BASE_URL", "https://sandbox.tradier.com/v1"),
  poll_interval_ms: String.to_integer(System.get_env("GEX_POLL_INTERVAL_MS", "60000"))
```

- [ ] **Step 3: Write adapter parsing test**

Create `test/gex/market_data/tradier_test.exs`:

```elixir
defmodule Gex.MarketData.TradierTest do
  use ExUnit.Case, async: true

  alias Gex.MarketData.Tradier

  test "normalizes option chain response into contracts" do
    body = %{
      "options" => %{
        "option" => [
          %{
            "option_type" => "call",
            "strike" => 5450.0,
            "open_interest" => 100,
            "root_symbol" => "SPX",
            "expiration_date" => "2026-06-19",
            "greeks" => %{"gamma" => 0.01},
            "underlying" => "SPX",
            "last" => 10.0,
            "bid" => 9.5,
            "ask" => 10.5
          }
        ]
      }
    }

    [contract] = Tradier.normalize_chain(body, 5425.0)

    assert contract.type == :call
    assert contract.strike == 5450.0
    assert contract.open_interest == 100
    assert contract.gamma == 0.01
    assert contract.underlying_price == 5425.0
    assert contract.contract_size == 100
  end
end
```

- [ ] **Step 4: Run test to verify it fails**

Run:

```bash
mix test test/gex/market_data/tradier_test.exs
```

Expected: fail because adapter does not exist.

- [ ] **Step 5: Implement adapter**

Create `lib/gex/market_data/tradier.ex` with `expirations/1`, `chain/2`, and public `normalize_chain/2`. Use `Req.get/2` with `Authorization: Bearer <token>` and `Accept: application/json`. Fetch expirations from `/markets/options/expirations?symbol=...`; fetch quote from `/markets/quotes?symbols=...`; fetch chain from `/markets/options/chains?symbol=...&expiration=YYYY-MM-DD&greeks=true`; normalize each contract to `Gex.MarketData.OptionContract`.

- [ ] **Step 6: Run adapter tests**

Run:

```bash
mix test test/gex/market_data/tradier_test.exs
```

Expected: pass.

- [ ] **Step 7: Commit if git is writable**

Run:

```bash
git add mix.exs mix.lock config/runtime.exs lib/gex/market_data/tradier.ex test/gex/market_data/tradier_test.exs
git commit -m "feat: add Tradier market data adapter"
```

Expected: commit succeeds if possible; otherwise continue.

## Task 5: Build Dashboard LiveView

**Files:**
- Modify: `lib/gex_web/router.ex`
- Create: `lib/gex_web/live/dashboard_live.ex`
- Test: `test/gex_web/live/dashboard_live_test.exs`

- [ ] **Step 1: Write LiveView test with stub provider**

Create `test/gex_web/live/dashboard_live_test.exs` with a test-only provider module returning two expirations and deterministic contracts. Test that `/` renders `SPX`, `Flip Point`, `Call Wall`, `Put Wall`, `Max Pain`, and chart data text/markup.

- [ ] **Step 2: Run test to verify it fails**

Run:

```bash
mix test test/gex_web/live/dashboard_live_test.exs
```

Expected: fail because dashboard route or LiveView does not exist.

- [ ] **Step 3: Route root to dashboard**

In `lib/gex_web/router.ex`, replace the generated root route with:

```elixir
live "/", DashboardLive, :index
```

- [ ] **Step 4: Implement LiveView**

Create `lib/gex_web/live/dashboard_live.ex` that:

- Initializes with symbol `SPX`.
- Reads provider from `Application.get_env(:gex, :market_data_provider, Gex.MarketData.Tradier)`.
- Loads expirations and the nearest expiration on mount.
- Polls by sending `:refresh` every configured interval.
- Handles `submit_symbol` and `select_expiration` events.
- Renders metric cards, SVG chart, expiration selector, provider status, errors, and strike table.

- [ ] **Step 5: Run LiveView test**

Run:

```bash
mix test test/gex_web/live/dashboard_live_test.exs
```

Expected: pass.

- [ ] **Step 6: Commit if git is writable**

Run:

```bash
git add lib/gex_web/router.ex lib/gex_web/live/dashboard_live.ex test/gex_web/live/dashboard_live_test.exs
git commit -m "feat: add live GEX dashboard"
```

Expected: commit succeeds if possible; otherwise continue.

## Task 6: Polish UI, README, and Verification

**Files:**
- Modify: `lib/gex_web/live/dashboard_live.ex`
- Modify: `assets/css/app.css`
- Modify: `README.md`

- [ ] **Step 1: Style the trading-desk dashboard**

Update CSS and LiveView markup for a dense dashboard: dark header, readable metric cards, chart markers, signed positive/negative colors, responsive strike table, and explicit delayed-data label.

- [ ] **Step 2: Document setup**

Add README instructions:

```bash
export TRADIER_TOKEN="your_token"
export TRADIER_BASE_URL="https://sandbox.tradier.com/v1"
mix setup
mix phx.server
```

Explain that sandbox data is delayed and real-time requires Tradier brokerage entitlement.

- [ ] **Step 3: Run full verification**

Run:

```bash
mix format
mix test
mix phx.server
```

Expected: format succeeds, tests pass, and Phoenix serves the dashboard locally.

- [ ] **Step 4: Commit if git is writable**

Run:

```bash
git add lib/gex_web/live/dashboard_live.ex assets/css/app.css README.md
git commit -m "polish: document and style GEX dashboard"
```

Expected: commit succeeds if possible; otherwise continue.
