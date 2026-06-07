defmodule Gex.MarketData.Tradier do
  @moduledoc "Tradier REST adapter for delayed or entitled option-chain data."

  @behaviour Gex.MarketData.Provider

  alias Gex.MarketData.OptionContract

  @impl true
  def expirations(symbol) when is_binary(symbol) do
    with {:ok, body} <- get("/markets/options/expirations", symbol: normalize_symbol(symbol)) do
      {:ok, normalize_expirations(body)}
    end
  end

  @impl true
  def chain(symbol, %Date{} = expiration) when is_binary(symbol) do
    symbol = normalize_symbol(symbol)

    with {:ok, spot} <- underlying_quote(symbol),
         {:ok, body} <-
           get("/markets/options/chains",
             symbol: symbol,
             expiration: Date.to_iso8601(expiration),
             greeks: "true"
           ) do
      {:ok, normalize_chain(body, spot)}
    end
  end

  def underlying_quote(symbol) do
    with {:ok, body} <- get("/markets/quotes", symbols: normalize_symbol(symbol)),
         {:ok, quote} <- fetch_quote(body),
         price when is_number(price) <-
           number(first_present(quote, ["last", "bid", "ask", "close"])) do
      {:ok, price}
    else
      nil -> {:error, :missing_underlying_price}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_quote_response, other}}
    end
  end

  def normalize_expirations(%{"expirations" => %{"date" => dates}}) when is_list(dates) do
    dates
    |> Enum.map(&Date.from_iso8601!/1)
    |> Enum.sort(Date)
  end

  def normalize_expirations(%{"expirations" => %{"date" => date}}) when is_binary(date) do
    [Date.from_iso8601!(date)]
  end

  def normalize_expirations(_body), do: []

  def normalize_chain(%{"options" => %{"option" => options}}, underlying_price)
      when is_list(options) do
    options
    |> Enum.map(&normalize_contract(&1, underlying_price))
    |> Enum.reject(&is_nil/1)
  end

  def normalize_chain(%{"options" => %{"option" => option}}, underlying_price)
      when is_map(option) do
    normalize_chain(%{"options" => %{"option" => [option]}}, underlying_price)
  end

  def normalize_chain(_body, _underlying_price), do: []

  defp normalize_contract(raw, underlying_price) do
    with {:ok, type} <- option_type(raw["option_type"]),
         strike when is_number(strike) <- number(raw["strike"]),
         open_interest when is_integer(open_interest) <- integer(raw["open_interest"]),
         gamma when is_number(gamma) <- number(get_in(raw, ["greeks", "gamma"])) do
      %OptionContract{
        type: type,
        strike: strike,
        open_interest: open_interest,
        gamma: gamma,
        underlying_price: underlying_price,
        contract_size: integer(raw["contract_size"]) || 100,
        expiration: parse_date(raw["expiration_date"]),
        symbol: raw["symbol"] || raw["root_symbol"] || raw["underlying"],
        bid: number(raw["bid"]),
        ask: number(raw["ask"]),
        last: number(raw["last"])
      }
    else
      _ -> nil
    end
  end

  defp get(path, params) do
    config = Application.get_env(:gex, __MODULE__, [])
    token = Keyword.get(config, :token)
    base_url = Keyword.get(config, :base_url, "https://sandbox.tradier.com/v1")

    if is_nil(token) or token == "" do
      {:error, :missing_tradier_token}
    else
      request =
        Req.new(
          base_url: base_url,
          auth: {:bearer, token},
          headers: [{"Accept", "application/json"}]
        )

      case Req.get(request, url: path, params: params) do
        {:ok, %{status: status, body: body}} when status in 200..299 ->
          {:ok, body}

        {:ok, %{status: status, body: body}} ->
          {:error, {:http_error, status, body}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp fetch_quote(%{"quotes" => %{"quote" => quote}}) when is_map(quote), do: {:ok, quote}
  defp fetch_quote(%{"quotes" => %{"quote" => [quote | _]}}), do: {:ok, quote}
  defp fetch_quote(_body), do: {:error, :missing_quote}

  defp first_present(map, keys) do
    Enum.find_value(keys, &Map.get(map, &1))
  end

  defp option_type("call"), do: {:ok, :call}
  defp option_type("put"), do: {:ok, :put}
  defp option_type(:call), do: {:ok, :call}
  defp option_type(:put), do: {:ok, :put}
  defp option_type(_), do: :error

  defp normalize_symbol(symbol) do
    symbol
    |> String.trim()
    |> String.upcase()
  end

  defp parse_date(nil), do: nil
  defp parse_date(date), do: Date.from_iso8601!(date)

  defp number(nil), do: nil
  defp number(value) when is_float(value), do: value
  defp number(value) when is_integer(value), do: value * 1.0

  defp number(value) when is_binary(value) do
    case Float.parse(value) do
      {number, _rest} -> number
      :error -> nil
    end
  end

  defp integer(nil), do: nil
  defp integer(value) when is_integer(value), do: value
  defp integer(value) when is_float(value), do: round(value)

  defp integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, _rest} -> number
      :error -> nil
    end
  end
end
