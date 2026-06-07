defmodule Gex.MarketData.Ibkr.Cache do
  @moduledoc """
  Small ETS-backed cache for IBKR security definition metadata.

  Snapshot market data is intentionally not long-lived here; this cache is for
  stable metadata such as security search results, strikes, and option conids.
  """

  use GenServer

  @table __MODULE__

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, name, name: name)
  end

  def get_or_store(server \\ __MODULE__, key, ttl_ms, fetch) when is_function(fetch, 0) do
    table = table(server)
    now = System.monotonic_time(:millisecond)

    case lookup(table, key, now) do
      {:ok, value} ->
        {:ok, value}

      :miss ->
        case fetch.() do
          {:ok, value} ->
            true = :ets.insert(table, {key, now + ttl_ms, value})
            {:ok, value}

          {:error, _reason} = error ->
            error
        end
    end
  end

  def clear(server \\ __MODULE__) do
    table = table(server)
    :ets.delete_all_objects(table)
    :ok
  end

  @impl true
  def init(name) do
    {:ok, ensure_named_table(name)}
  end

  defp lookup(table, key, now) do
    case :ets.lookup(table, key) do
      [{^key, expires_at, value}] when expires_at > now -> {:ok, value}
      [{^key, _expires_at, _value}] -> :miss
      [] -> :miss
    end
  end

  defp table(__MODULE__), do: ensure_named_table(@table)

  defp table(server) do
    :sys.get_state(server)
  end

  defp ensure_named_table(name) do
    case :ets.info(name) do
      :undefined ->
        :ets.new(name, [
          :set,
          :named_table,
          :public,
          read_concurrency: true,
          write_concurrency: true
        ])

      _info ->
        name
    end
  end
end
