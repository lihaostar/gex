defmodule Gex.Repo do
  use Ecto.Repo,
    otp_app: :gex,
    adapter: Ecto.Adapters.SQLite3
end
