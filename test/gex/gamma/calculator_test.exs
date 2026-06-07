defmodule Gex.Gamma.CalculatorTest do
  use ExUnit.Case, async: true

  alias Gex.Gamma.Calculator
  alias Gex.MarketData.OptionContract

  test "summarizes walls, max pain, flip point, and chart rows from normalized contracts" do
    contracts = [
      %OptionContract{
        type: :call,
        strike: 5400.0,
        open_interest: 100,
        gamma: 0.010,
        underlying_price: 5425.0,
        contract_size: 100
      },
      %OptionContract{
        type: :call,
        strike: 5450.0,
        open_interest: 300,
        gamma: 0.020,
        underlying_price: 5425.0,
        contract_size: 100
      },
      %OptionContract{
        type: :put,
        strike: 5400.0,
        open_interest: 250,
        gamma: 0.015,
        underlying_price: 5425.0,
        contract_size: 100
      },
      %OptionContract{
        type: :put,
        strike: 5350.0,
        open_interest: 400,
        gamma: 0.012,
        underlying_price: 5425.0,
        contract_size: 100
      }
    ]

    result = Calculator.summarize(contracts)

    assert result.call_wall == 5450.0
    assert result.put_wall == 5350.0
    assert result.max_pain == 5400.0
    assert is_number(result.flip_point)
    assert Enum.map(result.rows, & &1.strike) == [5350.0, 5400.0, 5450.0]
    assert Enum.any?(result.rows, &(&1.net_gex != 0))
  end

  test "call and put walls use open interest summed across expirations by strike" do
    contracts = [
      %OptionContract{
        type: :call,
        strike: 5400.0,
        open_interest: 300,
        gamma: 0.010,
        underlying_price: 5425.0,
        contract_size: 100,
        expiration: ~D[2026-06-12]
      },
      %OptionContract{
        type: :call,
        strike: 5450.0,
        open_interest: 200,
        gamma: 0.010,
        underlying_price: 5425.0,
        contract_size: 100,
        expiration: ~D[2026-06-12]
      },
      %OptionContract{
        type: :call,
        strike: 5450.0,
        open_interest: 200,
        gamma: 0.010,
        underlying_price: 5425.0,
        contract_size: 100,
        expiration: ~D[2026-06-13]
      },
      %OptionContract{
        type: :put,
        strike: 5350.0,
        open_interest: 100,
        gamma: 0.010,
        underlying_price: 5425.0,
        contract_size: 100,
        expiration: ~D[2026-06-12]
      },
      %OptionContract{
        type: :put,
        strike: 5300.0,
        open_interest: 60,
        gamma: 0.010,
        underlying_price: 5425.0,
        contract_size: 100,
        expiration: ~D[2026-06-12]
      },
      %OptionContract{
        type: :put,
        strike: 5300.0,
        open_interest: 60,
        gamma: 0.010,
        underlying_price: 5425.0,
        contract_size: 100,
        expiration: ~D[2026-06-13]
      }
    ]

    result = Calculator.summarize(contracts)

    assert result.call_wall == 5450.0
    assert result.put_wall == 5300.0
  end
end
