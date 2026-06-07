defmodule Gex.MarketData.Ibkr.CacheTest do
  use ExUnit.Case, async: true

  alias Gex.MarketData.Ibkr.Cache

  test "stores successful values until ttl expires" do
    start_supervised!({Cache, name: __MODULE__.SuccessCache})
    counter = :counters.new(1, [])

    fetch = fn ->
      :counters.add(counter, 1, 1)
      {:ok, :value}
    end

    assert {:ok, :value} = Cache.get_or_store(__MODULE__.SuccessCache, :key, 1_000, fetch)
    assert {:ok, :value} = Cache.get_or_store(__MODULE__.SuccessCache, :key, 1_000, fetch)
    assert :counters.get(counter, 1) == 1
  end

  test "re-fetches expired values" do
    start_supervised!({Cache, name: __MODULE__.ExpiredCache})
    counter = :counters.new(1, [])

    fetch = fn ->
      :counters.add(counter, 1, 1)
      {:ok, :value}
    end

    assert {:ok, :value} = Cache.get_or_store(__MODULE__.ExpiredCache, :key, -1, fetch)
    assert {:ok, :value} = Cache.get_or_store(__MODULE__.ExpiredCache, :key, -1, fetch)
    assert :counters.get(counter, 1) == 2
  end

  test "does not cache errors" do
    start_supervised!({Cache, name: __MODULE__.ErrorCache})
    counter = :counters.new(1, [])

    fetch = fn ->
      :counters.add(counter, 1, 1)
      {:error, :unavailable}
    end

    assert {:error, :unavailable} = Cache.get_or_store(__MODULE__.ErrorCache, :key, 1_000, fetch)
    assert {:error, :unavailable} = Cache.get_or_store(__MODULE__.ErrorCache, :key, 1_000, fetch)
    assert :counters.get(counter, 1) == 2
  end
end
