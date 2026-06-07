defmodule Gex.MarketData.Ibkr do
  @moduledoc """
  IBKR Client Portal Web API adapter.

  This adapter expects the local Client Portal Gateway to be running and logged in.
  It uses REST snapshots, so data is real-time, delayed, or unavailable according to
  the user's IBKR market-data entitlements.
  """

  @behaviour Gex.MarketData.Provider

  alias Gex.MarketData.OptionContract
  alias Gex.MarketData.Ibkr.Cache
  require Logger

  @market_data_fields "31,84,86,6509,7308,7309,7638"
  @strike_side_count 20
  @metadata_ttl_ms :timer.hours(6)
  @accounts_ttl_ms :timer.minutes(1)
  @underlying_quote_ttl_ms :timer.seconds(5)
  @snapshot_retry_delay_ms 750
  @month_names %{
    "JAN" => 1,
    "FEB" => 2,
    "MAR" => 3,
    "APR" => 4,
    "MAY" => 5,
    "JUN" => 6,
    "JUL" => 7,
    "AUG" => 8,
    "SEP" => 9,
    "OCT" => 10,
    "NOV" => 11,
    "DEC" => 12
  }

  @impl true
  def expirations(symbol) when is_binary(symbol) do
    with {:ok, search} <- search(symbol),
         {:ok, underlying} <- underlying_contract(search),
         {:ok, spot} <- underlying_quote(underlying["conid"]),
         {:ok, expirations} <- expirations_for_underlying(underlying["conid"], search, spot) do
      {:ok, expirations}
    end
  end

  @impl true
  def chain(symbol, %Date{} = expiration) when is_binary(symbol) do
    with {:ok, search} <- search(symbol),
         {:ok, underlying} <- underlying_contract(search),
         {:ok, spot} <- underlying_quote(underlying["conid"]),
         month <- date_to_month_token(expiration),
         {:ok, strikes_body} <- strikes(underlying["conid"], month),
         strikes <- chain_strikes(strikes_body, spot, strike_side_count()),
         {:ok, secdefs} <- option_contracts(underlying["conid"], month, strikes, expiration),
         {:ok, snapshots} <- snapshots(Enum.map(secdefs, & &1["conid"])) do
      contracts =
        normalize_chain_with_retry(secdefs, snapshots, spot, fn ->
          Process.sleep(snapshot_retry_delay_ms())
          snapshots(Enum.map(secdefs, & &1["conid"]))
        end)

      {:ok, contracts}
    end
  end

  def option_month_tokens(search_body) when is_list(search_body) do
    search_body
    |> Enum.flat_map(fn result ->
      result
      |> Map.get("sections", [])
      |> Enum.filter(&(&1["secType"] == "OPT"))
      |> Enum.flat_map(&split_months(&1["months"]))
    end)
    |> Enum.uniq()
  end

  def option_month_tokens(_body), do: []

  def normalize_expirations(contracts) when is_list(contracts) do
    contracts
    |> Enum.map(&parse_ibkr_date(&1["maturityDate"]))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort(Date)
  end

  def normalize_expirations(_body), do: []

  def filter_expiration(contracts, %Date{} = expiration) do
    Enum.filter(contracts, &(parse_ibkr_date(&1["maturityDate"]) == expiration))
  end

  def select_strikes(strikes_body, spot, limit) do
    strikes_body
    |> strike_values()
    |> Enum.sort_by(&abs(&1 - spot))
    |> Enum.take(limit)
    |> Enum.sort()
  end

  def chain_strikes(strikes_body) do
    strikes_body
    |> strike_values()
    |> Enum.sort()
  end

  def chain_strikes(strikes_body, spot, side_count) do
    strikes = chain_strikes(strikes_body)
    below = strikes |> Enum.filter(&(&1 < spot)) |> Enum.take(-side_count)
    at_spot = Enum.filter(strikes, &(&1 == spot))
    above = strikes |> Enum.filter(&(&1 > spot)) |> Enum.take(side_count)

    below ++ at_spot ++ above
  end

  def option_info_params(underlying_conid, month, strike) do
    [
      conid: underlying_conid,
      secType: "OPT",
      month: month,
      strike: strike
    ]
  end

  def map_strikes(strikes, max_concurrency, fun) when is_function(fun, 1) do
    strikes
    |> Task.async_stream(fun,
      max_concurrency: max_concurrency,
      ordered: true,
      timeout: :infinity
    )
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, {:ok, result}}, {:ok, results} ->
        {:cont, {:ok, [result | results]}}

      {:ok, {:error, reason}}, {:ok, _results} ->
        {:halt, {:error, reason}}

      {:exit, reason}, {:ok, _results} ->
        {:halt, {:error, reason}}
    end)
    |> case do
      {:ok, results} -> {:ok, Enum.reverse(results)}
      {:error, reason} -> {:error, reason}
    end
  end

  def normalize_chain(secdefs, snapshots, underlying_price) do
    snapshot_by_conid = Map.new(snapshots, &{to_string(&1["conid"]), &1})

    secdefs
    |> Enum.map(fn secdef ->
      snapshot = Map.get(snapshot_by_conid, to_string(secdef["conid"]), %{})
      normalize_contract(secdef, snapshot, underlying_price)
    end)
    |> Enum.reject(&is_nil/1)
  end

  def normalize_chain_with_retry(secdefs, snapshots, underlying_price, retry_snapshots)
      when is_function(retry_snapshots, 0) do
    contracts = normalize_chain(secdefs, snapshots, underlying_price)

    if contracts == [] and secdefs != [] do
      Logger.info("IBKR option snapshot returned no usable Greeks/OI; retrying once")

      case retry_snapshots.() do
        {:ok, retry_rows} -> normalize_chain(secdefs, retry_rows, underlying_price)
        {:error, _reason} -> contracts
      end
    else
      contracts
    end
  end

  def underlying_price_with_retry(snapshots, retry_snapshots)
      when is_function(retry_snapshots, 0) do
    case underlying_price_from_snapshots(snapshots) do
      {:ok, price} ->
        {:ok, price}

      {:error, :missing_underlying_price} ->
        Logger.info("IBKR underlying snapshot returned no usable price; retrying once")

        case retry_snapshots.() do
          {:ok, retry_rows} -> underlying_price_from_snapshots(retry_rows)
          {:error, reason} -> {:error, reason}
        end
    end
  end

  def underlying_price_from_snapshots([snapshot | _]) do
    case number(first_present(snapshot, ["31", "84", "86"])) do
      nil -> {:error, :missing_underlying_price}
      price -> {:ok, price}
    end
  end

  def underlying_price_from_snapshots(_snapshots), do: {:error, :missing_underlying_price}

  def market_data_availability(snapshot) do
    case snapshot["6509"] do
      <<"R", _rest::binary>> -> :realtime
      <<"D", _rest::binary>> -> :delayed
      <<"Z", _rest::binary>> -> :frozen
      <<"Y", _rest::binary>> -> :frozen_delayed
      <<"N", _rest::binary>> -> :not_subscribed
      <<"O", _rest::binary>> -> :agreement_incomplete
      _ -> :unknown
    end
  end

  def underlying_contract(search_body) when is_list(search_body) do
    search_body
    |> Enum.find(&underlying_with_options?/1)
    |> case do
      nil -> nested_underlying_contract(search_body)
      contract -> {:ok, contract}
    end
  end

  def underlying_contract(_), do: {:error, :missing_underlying_contract}

  defp normalize_contract(secdef, snapshot, underlying_price) do
    with {:ok, type} <- option_type(secdef["right"]),
         strike when is_number(strike) <- number(secdef["strike"]),
         open_interest when is_integer(open_interest) <- integer(snapshot["7638"]),
         delta when is_number(delta) <- number(snapshot["7308"]),
         true <- in_delta_range?(delta),
         gamma when is_number(gamma) <- number(snapshot["7309"]) do
      %OptionContract{
        type: type,
        strike: strike,
        open_interest: open_interest,
        delta: delta,
        gamma: gamma,
        underlying_price: underlying_price,
        contract_size: integer(secdef["multiplier"]) || 100,
        expiration: parse_ibkr_date(secdef["maturityDate"]),
        symbol: secdef["symbol"],
        bid: number(snapshot["84"]),
        ask: number(snapshot["86"]),
        last: number(snapshot["31"]),
        data_updated_at: parse_epoch_ms(snapshot["_updated"])
      }
    else
      _ -> nil
    end
  end

  defp in_delta_range?(delta), do: abs(delta) >= 0.1 and abs(delta) <= 0.9

  defp search(symbol) do
    symbol = normalize_symbol(symbol)

    cached({:search, symbol}, cache_ttl(:metadata), fn ->
      get("/iserver/secdef/search", symbol: symbol)
    end)
  end

  defp strikes(conid, month) do
    cached({:strikes, to_string(conid), month}, cache_ttl(:metadata), fn ->
      get("/iserver/secdef/strikes", conid: conid, sectype: "OPT", month: month)
    end)
  end

  defp underlying_quote(conid) do
    cached({:underlying_quote, to_string(conid)}, cache_ttl(:underlying_quote), fn ->
      with :ok <- ensure_accounts_loaded(),
           {:ok, [snapshot | _]} <- snapshots([conid], "31,84,86") do
        underlying_price_with_retry([snapshot], fn ->
          Process.sleep(snapshot_retry_delay_ms())
          snapshots([conid], "31,84,86")
        end)
      end
    end)
  end

  defp expirations_for_underlying(underlying_conid, search, spot) do
    contracts =
      search
      |> option_month_tokens()
      |> Enum.take(expiration_month_limit())
      |> Enum.reduce_while({:ok, []}, fn month, {:ok, acc} ->
        with {:ok, strikes_body} <- strikes(underlying_conid, month),
             [strike | _] <- select_strikes(strikes_body, spot, 1),
             {:ok, contracts} <- option_contracts_for_strike(underlying_conid, month, strike) do
          {:cont, {:ok, acc ++ contracts}}
        else
          {:error, reason} -> {:halt, {:error, reason}}
          [] -> {:cont, {:ok, acc}}
          _ -> {:cont, {:ok, acc}}
        end
      end)

    with {:ok, contracts} <- contracts do
      {:ok, normalize_expirations(contracts)}
    end
  end

  defp option_contracts(underlying_conid, month, strikes, expiration) do
    case map_strikes(strikes, secdef_concurrency(), fn strike ->
           option_contracts_for_strike(underlying_conid, month, strike)
         end) do
      {:ok, results} ->
        contracts =
          results
          |> Enum.flat_map(& &1)
          |> Enum.filter(&(&1["secType"] == "OPT"))
          |> filter_expiration(expiration)

        {:ok, contracts}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp option_contracts_for_strike(underlying_conid, month, strike) do
    cached(
      {:option_contracts, to_string(underlying_conid), month, strike},
      cache_ttl(:metadata),
      fn ->
        with {:ok, body} <-
               get("/iserver/secdef/info", option_info_params(underlying_conid, month, strike)) do
          {:ok, List.wrap(body)}
        end
      end
    )
  end

  defp snapshots(conids, fields \\ @market_data_fields)

  defp snapshots([], _fields), do: {:ok, []}

  defp snapshots(conids, fields) do
    with :ok <- ensure_accounts_loaded() do
      conids
      |> Enum.chunk_every(100)
      |> Enum.reduce_while({:ok, []}, fn chunk, {:ok, acc} ->
        case get("/iserver/marketdata/snapshot",
               conids: Enum.join(chunk, ","),
               fields: fields
             ) do
          {:ok, rows} when is_list(rows) -> {:cont, {:ok, acc ++ rows}}
          {:ok, row} when is_map(row) -> {:cont, {:ok, acc ++ [row]}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end
  end

  defp ensure_accounts_loaded do
    case cached(:accounts, cache_ttl(:accounts), fn -> get("/iserver/accounts", []) end) do
      {:ok, _body} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp cached(key, ttl_ms, fetch) do
    Cache.get_or_store(cache_server(), key, ttl_ms, fetch)
  end

  defp nested_underlying_contract([first | _]) do
    contract =
      first
      |> Map.get("contracts", [])
      |> Enum.find(&Map.has_key?(&1, "conid"))

    case contract do
      nil -> {:error, :missing_underlying_contract}
      contract -> {:ok, contract}
    end
  end

  defp nested_underlying_contract(_), do: {:error, :missing_underlying_contract}

  defp underlying_with_options?(contract) do
    section_types =
      contract
      |> Map.get("sections", [])
      |> Enum.map(& &1["secType"])

    Map.has_key?(contract, "conid") and "OPT" in section_types and
      Enum.any?(section_types, &(&1 in ["IND", "STK", "ETF"]))
  end

  defp get(path, params) do
    request = request()
    Logger.info("IBKR API GET #{path} #{inspect(log_params(params))}")

    case Req.get(request, url: path, params: params) do
      {:ok, %{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %{status: status, body: body}} ->
        Logger.warning("IBKR API GET #{path} failed status=#{status}")
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        Logger.warning("IBKR API GET #{path} failed reason=#{inspect(reason)}")
        {:error, reason}
    end
  end

  defp log_params(params) do
    params
    |> Enum.map(fn
      {:conids, conids} when is_binary(conids) ->
        {:conids_count, conids |> String.split(",", trim: true) |> length()}

      {key, value} ->
        {key, value}
    end)
  end

  defp request do
    config = Application.get_env(:gex, __MODULE__, [])
    base_url = Keyword.get(config, :base_url, "https://localhost:5001/v1/api")
    verify_ssl? = Keyword.get(config, :verify_ssl?, false)

    options = [
      base_url: base_url,
      headers: [{"Accept", "application/json"}]
    ]

    options =
      if verify_ssl? do
        options
      else
        Keyword.put(options, :connect_options, transport_opts: [verify: :verify_none])
      end

    Req.new(options)
  end

  defp expiration_month_limit do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:expiration_month_limit, 3)
  end

  defp strike_side_count do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:strike_side_count, @strike_side_count)
  end

  defp secdef_concurrency do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:secdef_concurrency, 2)
  end

  defp snapshot_retry_delay_ms do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:snapshot_retry_delay_ms, @snapshot_retry_delay_ms)
  end

  defp cache_server do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:cache_server, Cache)
  end

  defp cache_ttl(:metadata) do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:metadata_cache_ttl_ms, @metadata_ttl_ms)
  end

  defp cache_ttl(:accounts) do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:accounts_cache_ttl_ms, @accounts_ttl_ms)
  end

  defp cache_ttl(:underlying_quote) do
    :gex
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:underlying_quote_cache_ttl_ms, @underlying_quote_ttl_ms)
  end

  defp strike_values(%{"call" => calls, "put" => puts}) do
    (List.wrap(calls) ++ List.wrap(puts))
    |> Enum.map(&number/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp strike_values(_body), do: []

  defp split_months(nil), do: []
  defp split_months(months) when is_list(months), do: months
  defp split_months(months) when is_binary(months), do: String.split(months, ";", trim: true)

  defp date_to_month_token(%Date{year: year, month: month}) do
    month_name =
      @month_names
      |> Enum.find(fn {_name, number} -> number == month end)
      |> elem(0)

    month_name <> String.pad_leading(Integer.to_string(rem(year, 100)), 2, "0")
  end

  defp parse_ibkr_date(nil), do: nil

  defp parse_ibkr_date(<<year::binary-size(4), month::binary-size(2), day::binary-size(2)>>) do
    Date.from_iso8601!(year <> "-" <> month <> "-" <> day)
  end

  defp parse_ibkr_date(date), do: Date.from_iso8601!(date)

  defp parse_epoch_ms(nil), do: nil

  defp parse_epoch_ms(value) do
    with timestamp when is_integer(timestamp) <- integer(value),
         {:ok, datetime} <- DateTime.from_unix(timestamp, :millisecond) do
      datetime
    else
      _ -> nil
    end
  end

  defp first_present(map, keys) do
    Enum.find_value(keys, &Map.get(map, &1))
  end

  defp option_type("C"), do: {:ok, :call}
  defp option_type("P"), do: {:ok, :put}
  defp option_type("CALL"), do: {:ok, :call}
  defp option_type("PUT"), do: {:ok, :put}
  defp option_type(_), do: :error

  defp normalize_symbol(symbol) do
    symbol
    |> String.trim()
    |> String.upcase()
  end

  defp number(nil), do: nil
  defp number(value) when is_float(value), do: value
  defp number(value) when is_integer(value), do: value * 1.0

  defp number(value) when is_binary(value) do
    value = String.replace(value, ",", "")

    case Float.parse(value) do
      {number, _rest} -> number
      :error -> nil
    end
  end

  defp integer(nil), do: nil
  defp integer(value) when is_integer(value), do: value
  defp integer(value) when is_float(value), do: round(value)

  defp integer(value) when is_binary(value) do
    value = String.replace(value, ",", "")

    case Integer.parse(value) do
      {number, _rest} -> number
      :error -> nil
    end
  end
end
