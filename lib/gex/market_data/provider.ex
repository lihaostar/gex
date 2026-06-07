defmodule Gex.MarketData.Provider do
  @moduledoc "Behavior for option-chain data providers."

  @callback expirations(symbol :: String.t()) :: {:ok, [Date.t()]} | {:error, term()}
  @callback chain(symbol :: String.t(), expiration :: Date.t()) ::
              {:ok, [Gex.MarketData.OptionContract.t()]} | {:error, term()}
end
