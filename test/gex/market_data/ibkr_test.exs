defmodule Gex.MarketData.IbkrTest do
  use ExUnit.Case, async: true

  alias Gex.MarketData.Ibkr

  test "normalizes IBKR market data snapshots into option contracts" do
    secdefs = [
      %{
        "conid" => 654_371_995,
        "symbol" => "SPX",
        "secType" => "OPT",
        "right" => "P",
        "strike" => 3975.0,
        "maturityDate" => "20250116",
        "multiplier" => "100"
      },
      %{
        "conid" => 654_371_996,
        "symbol" => "SPX",
        "secType" => "OPT",
        "right" => "C",
        "strike" => 3975.0,
        "maturityDate" => "20250116",
        "multiplier" => "100"
      }
    ]

    snapshots = [
      %{
        "conid" => 654_371_995,
        "_updated" => 1_780_759_200_000,
        "31" => "12.40",
        "84" => "12.30",
        "86" => "12.50",
        "6509" => "RpB",
        "7308" => "-0.42",
        "7309" => "0.0041",
        "7638" => "2,120"
      },
      %{
        "conid" => 654_371_996,
        "_updated" => "1780759201000",
        "31" => "16.10",
        "84" => "15.90",
        "86" => "16.30",
        "6509" => "DpB",
        "7308" => "0.37",
        "7309" => "0.0033",
        "7638" => "980"
      }
    ]

    contracts = Ibkr.normalize_chain(secdefs, snapshots, 5425.0)

    assert Enum.map(contracts, & &1.type) == [:put, :call]
    assert Enum.map(contracts, & &1.open_interest) == [2120, 980]
    assert Enum.map(contracts, & &1.delta) == [-0.42, 0.37]
    assert Enum.map(contracts, & &1.gamma) == [0.0041, 0.0033]
    assert Enum.map(contracts, & &1.expiration) == [~D[2025-01-16], ~D[2025-01-16]]
    assert Enum.map(contracts, & &1.contract_size) == [100, 100]

    assert contracts
           |> Enum.map(& &1.data_updated_at)
           |> Enum.map(&DateTime.to_iso8601/1) == [
             "2026-06-06T15:20:00.000Z",
             "2026-06-06T15:20:01.000Z"
           ]
  end

  test "filters normalized contracts to absolute delta between 0.1 and 0.9" do
    secdefs = [
      %{
        "conid" => 1,
        "symbol" => "SPX",
        "right" => "C",
        "strike" => 7200.0,
        "maturityDate" => "20260605",
        "multiplier" => "100"
      },
      %{
        "conid" => 2,
        "symbol" => "SPX",
        "right" => "C",
        "strike" => 7250.0,
        "maturityDate" => "20260605",
        "multiplier" => "100"
      },
      %{
        "conid" => 3,
        "symbol" => "SPX",
        "right" => "P",
        "strike" => 7300.0,
        "maturityDate" => "20260605",
        "multiplier" => "100"
      },
      %{
        "conid" => 4,
        "symbol" => "SPX",
        "right" => "P",
        "strike" => 7350.0,
        "maturityDate" => "20260605",
        "multiplier" => "100"
      }
    ]

    snapshots = [
      %{"conid" => 1, "7308" => "0.09", "7309" => "0.001", "7638" => "100"},
      %{"conid" => 2, "7308" => "0.10", "7309" => "0.001", "7638" => "100"},
      %{"conid" => 3, "7308" => "-0.90", "7309" => "0.001", "7638" => "100"},
      %{"conid" => 4, "7308" => "-0.91", "7309" => "0.001", "7638" => "100"}
    ]

    contracts = Ibkr.normalize_chain(secdefs, snapshots, 7300.0)

    assert Enum.map(contracts, & &1.strike) == [7250.0, 7300.0]
    assert Enum.map(contracts, & &1.delta) == [0.10, -0.90]
  end

  test "retries snapshot normalization when first option snapshot has no usable greeks" do
    secdefs = [
      %{
        "conid" => 2,
        "symbol" => "SPX",
        "right" => "C",
        "strike" => 7250.0,
        "maturityDate" => "20260605",
        "multiplier" => "100"
      }
    ]

    first_snapshots = [%{"conid" => 2}]

    retry = fn ->
      {:ok, [%{"conid" => 2, "7308" => "0.40", "7309" => "0.002", "7638" => "100"}]}
    end

    contracts = Ibkr.normalize_chain_with_retry(secdefs, first_snapshots, 7300.0, retry)

    assert Enum.map(contracts, & &1.strike) == [7250.0]
    assert Enum.map(contracts, & &1.delta) == [0.40]
  end

  test "retries underlying price extraction when first snapshot is sparse" do
    retry = fn ->
      {:ok, [%{"conid" => 265_598, "31" => "307.78"}]}
    end

    assert Ibkr.underlying_price_with_retry([%{"conid" => 265_598}], retry) == {:ok, 307.78}
  end

  test "extracts option month tokens from security-definition search" do
    body = [
      %{
        "symbol" => "SPX",
        "sections" => [
          %{"secType" => "OPT", "months" => "JAN25;FEB25;MAR25"},
          %{"secType" => "IND", "months" => nil}
        ],
        "contracts" => [%{"conid" => 416_904, "exchange" => "CBOE"}]
      }
    ]

    assert Ibkr.option_month_tokens(body) == ["JAN25", "FEB25", "MAR25"]
  end

  test "normalizes consecutive expirations from option contract maturity dates" do
    contracts = [
      %{"maturityDate" => "20260605", "right" => "C"},
      %{"maturityDate" => "20260608", "right" => "C"},
      %{"maturityDate" => "20260609", "right" => "C"},
      %{"maturityDate" => "20260610", "right" => "C"},
      %{"maturityDate" => "20260610", "right" => "P"}
    ]

    assert Ibkr.normalize_expirations(contracts) == [
             ~D[2026-06-05],
             ~D[2026-06-08],
             ~D[2026-06-09],
             ~D[2026-06-10]
           ]
  end

  test "selects top-level index contract from SPX security-definition search" do
    body = [
      %{
        "conid" => "416904",
        "symbol" => "SPX",
        "description" => "CBOE",
        "sections" => [
          %{"secType" => "IND", "exchange" => "CBOE;"},
          %{"secType" => "OPT", "months" => "JUN26;JUL26", "exchange" => "SMART;CBOE;IBUSOPT"}
        ]
      }
    ]

    assert {:ok, %{"conid" => "416904", "symbol" => "SPX"}} = Ibkr.underlying_contract(body)
  end

  test "selects strikes near the underlying price" do
    strikes = %{
      "call" => [5200.0, 5300.0, 5400.0, 5500.0, 5600.0],
      "put" => [5200.0, 5300.0, 5400.0, 5500.0, 5600.0]
    }

    assert Ibkr.select_strikes(strikes, 5425.0, 3) == [5300.0, 5400.0, 5500.0]
  end

  test "uses configured strikes below and above spot before delta snapshot filtering" do
    strikes = %{
      "call" => [70.0, 80.0, 90.0, 95.0, 100.0, 105.0, 110.0, 120.0, 130.0],
      "put" => [70.0, 80.0, 90.0, 95.0, 100.0, 105.0, 110.0, 120.0, 130.0]
    }

    assert Ibkr.chain_strikes(strikes, 100.0, 2) == [90.0, 95.0, 100.0, 105.0, 110.0]
  end

  test "builds option info params per strike without splitting call and put requests" do
    assert Ibkr.option_info_params(416_904, "JUN26", 6000.0) == [
             conid: 416_904,
             secType: "OPT",
             month: "JUN26",
             strike: 6000.0
           ]
  end

  test "collects strike metadata concurrently while preserving result order" do
    result =
      Ibkr.map_strikes([1, 2, 3], 2, fn strike ->
        {:ok, [%{"strike" => strike}]}
      end)

    assert result == {:ok, [[%{"strike" => 1}], [%{"strike" => 2}], [%{"strike" => 3}]]}
  end

  test "returns the first strike metadata error" do
    result =
      Ibkr.map_strikes([1, 2, 3], 2, fn
        2 -> {:error, :rate_limited}
        strike -> {:ok, [%{"strike" => strike}]}
      end)

    assert result == {:error, :rate_limited}
  end

  test "filters option contracts to selected expiration" do
    contracts = [
      %{"maturityDate" => "20260605", "right" => "C"},
      %{"maturityDate" => "20260608", "right" => "C"},
      %{"maturityDate" => "20260608", "right" => "P"}
    ]

    assert Ibkr.filter_expiration(contracts, ~D[2026-06-08]) == [
             %{"maturityDate" => "20260608", "right" => "C"},
             %{"maturityDate" => "20260608", "right" => "P"}
           ]
  end
end
