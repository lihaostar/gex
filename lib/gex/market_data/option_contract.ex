defmodule Gex.MarketData.OptionContract do
  @moduledoc "Normalized option contract fields used by GEX calculations."

  @type option_type :: :call | :put

  @type t :: %__MODULE__{
          type: option_type(),
          strike: float(),
          open_interest: non_neg_integer(),
          delta: float() | nil,
          gamma: float() | nil,
          underlying_price: float(),
          contract_size: pos_integer(),
          expiration: Date.t() | nil,
          symbol: String.t() | nil,
          bid: float() | nil,
          ask: float() | nil,
          last: float() | nil,
          data_updated_at: DateTime.t() | nil
        }

  @enforce_keys [:type, :strike, :open_interest, :gamma, :underlying_price, :contract_size]
  defstruct [
    :type,
    :strike,
    :open_interest,
    :delta,
    :gamma,
    :underlying_price,
    :contract_size,
    :expiration,
    :symbol,
    :bid,
    :ask,
    :last,
    :data_updated_at
  ]
end
