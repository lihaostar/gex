defmodule Gex.Gamma.Calculator do
  @moduledoc "Calculates gamma exposure levels from normalized option contracts."

  def summarize(contracts) when is_list(contracts) do
    rows =
      contracts
      |> Enum.reject(&is_nil(&1.gamma))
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
      call_wall: wall_from_rows(rows, :call),
      put_wall: wall_from_rows(rows, :put),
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
      total +
        contract.gamma * contract.open_interest * contract.contract_size *
          contract.underlying_price * contract.underlying_price * 0.01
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

  defp wall_from_rows(rows, type) do
    oi_key =
      case type do
        :call -> :call_open_interest
        :put -> :put_open_interest
      end

    rows
    |> Enum.max_by(&Map.get(&1, oi_key), fn -> nil end)
    |> case do
      nil -> nil
      row -> row.strike
    end
  end

  defp max_pain(contracts) do
    contracts
    |> Enum.map(& &1.strike)
    |> Enum.uniq()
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
