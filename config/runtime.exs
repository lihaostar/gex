import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/gex start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :gex, GexWeb.Endpoint, server: true
end

config :gex, GexWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() != :test do
  market_data_provider =
    case System.get_env("GEX_PROVIDER", "ibkr") |> String.downcase() do
      "tradier" -> Gex.MarketData.Tradier
      _ -> Gex.MarketData.Ibkr
    end

  config :gex, :market_data_provider, market_data_provider
end

config :gex, Gex.MarketData.Tradier,
  token: System.get_env("TRADIER_TOKEN"),
  base_url: System.get_env("TRADIER_BASE_URL", "https://sandbox.tradier.com/v1")

config :gex, Gex.MarketData.Ibkr,
  base_url: System.get_env("IBKR_BASE_URL", "https://localhost:5000/v1/api"),
  verify_ssl?: System.get_env("IBKR_VERIFY_SSL", "false") == "true",
  expiration_month_limit: String.to_integer(System.get_env("IBKR_EXPIRATION_MONTH_LIMIT", "3")),
  strike_side_count: String.to_integer(System.get_env("IBKR_STRIKE_SIDE_COUNT", "20")),
  secdef_concurrency: String.to_integer(System.get_env("IBKR_SECDEF_CONCURRENCY", "2")),
  snapshot_retry_delay_ms:
    String.to_integer(System.get_env("IBKR_SNAPSHOT_RETRY_DELAY_MS", "750")),
  metadata_cache_ttl_ms:
    String.to_integer(System.get_env("IBKR_METADATA_CACHE_TTL_MS", "21600000")),
  accounts_cache_ttl_ms: String.to_integer(System.get_env("IBKR_ACCOUNTS_CACHE_TTL_MS", "60000")),
  underlying_quote_cache_ttl_ms:
    String.to_integer(System.get_env("IBKR_UNDERLYING_QUOTE_CACHE_TTL_MS", "5000"))

if config_env() == :prod do
  database_path =
    System.get_env("DATABASE_PATH") ||
      raise """
      environment variable DATABASE_PATH is missing.
      For example: /etc/gex/gex.db
      """

  config :gex, Gex.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :gex, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :gex, GexWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :gex, GexWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :gex, GexWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Here is an example configuration for Mailgun:
  #
  #     config :gex, Gex.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # Most non-SMTP adapters require an API client. Swoosh supports Req, Hackney,
  # and Finch out-of-the-box. This configuration is typically done at
  # compile-time in your config/prod.exs:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Req
  #
  # See https://hexdocs.pm/swoosh/Swoosh.html#module-installation for details.
end
