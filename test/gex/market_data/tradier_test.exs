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
    assert contract.expiration == ~D[2026-06-19]
  end

  test "normalizes expirations from list responses" do
    body = %{"expirations" => %{"date" => ["2026-06-12", "2026-06-19"]}}

    assert Tradier.normalize_expirations(body) == [~D[2026-06-12], ~D[2026-06-19]]
  end
end
