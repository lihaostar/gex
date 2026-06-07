defmodule GexWeb.DashboardLive do
  use GexWeb, :live_view

  alias Gex.Gamma.Calculator

  @default_symbol "SPX"

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(:page_title, "GEX Dashboard")
      |> assign(:symbol, @default_symbol)
      |> assign(:form, to_form(%{"symbol" => @default_symbol}))
      |> assign(:expirations, [])
      |> assign(:visible_expirations, [])
      |> assign(:enabled_expirations, MapSet.new())
      |> assign(:summary, empty_summary())
      |> assign(:loading, false)
      |> assign(:error, nil)
      |> assign(:last_updated_at, nil)
      |> assign(:last_updated_label, "Received")

    {:ok, socket}
  end

  @impl true
  def handle_event("submit_symbol", %{"symbol" => symbol}, socket) do
    symbol = normalize_symbol(symbol)
    preserve_enabled? = symbol == socket.assigns.symbol

    {:noreply,
     socket
     |> assign(:symbol, symbol)
     |> assign(:form, to_form(%{"symbol" => symbol}))
     |> load_symbol(symbol, preserve_enabled?)}
  end

  def handle_event("set_expirations", params, socket) do
    enabled_expirations =
      params
      |> expiration_params()
      |> parse_expiration_list()
      |> MapSet.new()

    {:noreply,
     socket
     |> assign(:enabled_expirations, enabled_expirations)
     |> load_chains(socket.assigns.symbol, MapSet.to_list(enabled_expirations))}
  end

  def handle_event("select_expiration_range", %{"count" => count}, socket) do
    count = parse_count(count)

    enabled_expirations =
      socket.assigns.visible_expirations
      |> upcoming_expirations()
      |> Enum.take(count)
      |> MapSet.new()

    {:noreply,
     socket
     |> assign(:enabled_expirations, enabled_expirations)
     |> load_chains(socket.assigns.symbol, MapSet.to_list(enabled_expirations))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <main class="min-h-screen bg-zinc-950 text-zinc-100">
        <section class="border-b border-zinc-800 bg-zinc-900/95">
          <div class="mx-auto flex max-w-7xl flex-col gap-4 px-4 py-5 lg:flex-row lg:items-center lg:justify-between">
            <div>
              <p class="text-xs font-semibold uppercase tracking-wider text-emerald-300">
                Real market data
              </p>
              <h1 class="text-2xl font-semibold tracking-normal text-white md:text-3xl">
                {@symbol} Gamma Exposure
              </h1>
            </div>

            <.form
              for={@form}
              id="symbol-form"
              phx-submit="submit_symbol"
              class="flex w-full flex-wrap items-center gap-2 lg:w-auto"
            >
              <input
                class="min-w-0 flex-1 rounded border border-zinc-700 bg-zinc-950 px-3 py-2 text-sm font-semibold text-white outline-none focus:border-emerald-400 lg:w-40"
                name="symbol"
                value={@symbol}
                aria-label="Symbol"
              />
              <button
                id="load-button"
                type="submit"
                phx-disable-with="Loading..."
                class="rounded bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300 disabled:cursor-wait disabled:opacity-70"
              >
                Load
              </button>
              <span
                id="load-status"
                role="status"
                class="hidden items-center gap-2 rounded border border-emerald-400/40 bg-emerald-400/10 px-3 py-2 text-sm font-semibold text-emerald-100 phx-submit-loading:inline-flex"
              >
                <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" />
                Fetching IBKR data
              </span>
            </.form>
          </div>
        </section>

        <section class="mx-auto max-w-7xl px-4 py-5">
          <div class="mb-4 flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
            <div class="flex flex-wrap items-center gap-2 text-sm text-zinc-300">
              <span class="rounded border border-zinc-700 px-2 py-1">
                Provider: {provider_name()}
              </span>
              <span class="rounded border border-amber-500/40 bg-amber-500/10 px-2 py-1 text-amber-200">
                Live or delayed based on provider entitlement
              </span>
              <span :if={@last_updated_at} class="rounded border border-zinc-700 px-2 py-1">
                {@last_updated_label} {format_updated_at(@last_updated_at)}
              </span>
            </div>

            <div :if={@visible_expirations != []} class="flex flex-wrap items-center gap-2">
              <span class="text-sm text-zinc-400">
                {MapSet.size(@enabled_expirations)} expirations enabled
              </span>
              <button
                type="button"
                phx-click="select_expiration_range"
                phx-value-count="7"
                class="rounded border border-zinc-700 px-3 py-2 text-sm font-semibold text-zinc-100 hover:border-emerald-400"
              >
                Next 7
              </button>
              <button
                type="button"
                phx-click="select_expiration_range"
                phx-value-count="30"
                class="rounded border border-zinc-700 px-3 py-2 text-sm font-semibold text-zinc-100 hover:border-emerald-400"
              >
                Next 30
              </button>
            </div>
          </div>

          <form
            :if={@visible_expirations != []}
            id="expiration-form"
            phx-change="set_expirations"
            class="mb-4 rounded border border-zinc-800 bg-zinc-900 p-3"
          >
            <div class="mb-2 flex items-center justify-between gap-3">
              <h2 class="text-sm font-semibold uppercase text-zinc-300">Expirations</h2>
              <p class="text-xs text-zinc-500">Previous available plus next 50 available dates</p>
            </div>
            <div class="grid max-h-40 gap-2 overflow-auto pr-1 sm:grid-cols-2 md:grid-cols-3 xl:grid-cols-6">
              <label
                :for={expiration <- @visible_expirations}
                class={[
                  "flex items-center gap-2 rounded border px-2 py-2 text-sm",
                  if(MapSet.member?(@enabled_expirations, expiration),
                    do: "border-emerald-500/70 bg-emerald-500/10 text-emerald-100",
                    else: "border-zinc-800 bg-zinc-950 text-zinc-300"
                  )
                ]}
              >
                <input
                  type="checkbox"
                  name="expirations[]"
                  value={Date.to_iso8601(expiration)}
                  checked={MapSet.member?(@enabled_expirations, expiration)}
                  class="h-4 w-4 rounded border-zinc-700 bg-zinc-950 text-emerald-400"
                />
                <span>{format_expiration_label(expiration)}</span>
              </label>
            </div>
          </form>

          <div
            :if={@error}
            class="mb-4 rounded border border-red-500/50 bg-red-500/10 px-4 py-3 text-sm text-red-100"
          >
            <span class="font-semibold">Provider error:</span> {inspect(@error)}
          </div>

          <div class="grid gap-3 md:grid-cols-2 xl:grid-cols-5">
            <.metric_card label="Spot" value={format_level(@summary.spot)} />
            <.metric_card label="Flip Point" value={format_level(@summary.flip_point)} />
            <.metric_card label="Call Wall" value={format_level(@summary.call_wall)} />
            <.metric_card label="Put Wall" value={format_level(@summary.put_wall)} />
            <.metric_card label="Max Pain" value={format_level(@summary.max_pain)} />
          </div>

          <div class="mt-5 grid gap-5 xl:grid-cols-[1fr_420px]">
            <section class="rounded border border-zinc-800 bg-zinc-900 p-4">
              <div class="mb-3 flex items-center justify-between">
                <h2 class="text-lg font-semibold text-white">Gamma Curve</h2>
                <span class="text-xs text-zinc-400">Signed bars and cumulative curve by strike</span>
              </div>
              <.gamma_chart summary={@summary} />
            </section>

            <section class="rounded border border-zinc-800 bg-zinc-900 p-4">
              <h2 class="mb-3 text-lg font-semibold text-white">Strike Table</h2>
              <div class="max-h-[460px] overflow-auto">
                <table class="w-full text-left text-sm">
                  <thead class="sticky top-0 bg-zinc-900 text-xs uppercase text-zinc-400">
                    <tr>
                      <th class="py-2 pr-3">Strike</th>
                      <th class="py-2 pr-3 text-right">Call OI</th>
                      <th class="py-2 pr-3 text-right">Put OI</th>
                      <th class="py-2 text-right">Net GEX</th>
                    </tr>
                  </thead>
                  <tbody class="divide-y divide-zinc-800">
                    <tr :for={row <- @summary.rows}>
                      <td class="py-2 pr-3 font-medium text-white">{format_level(row.strike)}</td>
                      <td class="py-2 pr-3 text-right text-zinc-300">
                        {format_int(row.call_open_interest)}
                      </td>
                      <td class="py-2 pr-3 text-right text-zinc-300">
                        {format_int(row.put_open_interest)}
                      </td>
                      <td class={[
                        "py-2 text-right font-semibold",
                        if(row.net_gex >= 0, do: "text-emerald-300", else: "text-red-300")
                      ]}>
                        {format_gex(row.net_gex)}
                      </td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </section>
          </div>
        </section>
      </main>
    </Layouts.app>
    """
  end

  defp metric_card(assigns) do
    ~H"""
    <article class="rounded border border-zinc-800 bg-zinc-900 p-4">
      <p class="text-xs font-semibold uppercase text-zinc-400">{@label}</p>
      <p class="mt-2 text-2xl font-semibold text-white">{@value}</p>
    </article>
    """
  end

  defp gamma_chart(%{summary: %{rows: []}} = assigns) do
    ~H"""
    <div class="flex h-80 items-center justify-center rounded border border-dashed border-zinc-700 text-sm text-zinc-400">
      No gamma data available for this symbol and expiration.
    </div>
    """
  end

  defp gamma_chart(assigns) do
    chart = chart_model(assigns.summary)
    assigns = assign(assigns, :chart, chart)

    ~H"""
    <svg
      viewBox="0 0 900 360"
      role="img"
      aria-label="Gamma exposure chart"
      class="h-80 w-full overflow-visible"
    >
      <line x1="52" y1="180" x2="860" y2="180" stroke="#52525b" stroke-width="1" />
      <line x1="52" y1="24" x2="52" y2="320" stroke="#52525b" stroke-width="1" />

      <g :for={bar <- @chart.bars}>
        <rect
          x={bar.x}
          y={bar.y}
          width={bar.width}
          height={bar.height}
          fill={bar.fill}
          opacity="0.78"
          rx="2"
        />
      </g>

      <polyline
        points={@chart.curve_points}
        fill="none"
        stroke="#f8fafc"
        stroke-width="2.5"
        stroke-linejoin="round"
        stroke-linecap="round"
      />

      <.chart_marker :if={@chart.spot_x} x={@chart.spot_x} label="Spot" color="#38bdf8" />
      <.chart_marker :if={@chart.flip_x} x={@chart.flip_x} label="Flip" color="#facc15" />
      <.chart_marker
        :if={@chart.call_wall_x}
        x={@chart.call_wall_x}
        label="Call wall"
        color="#22c55e"
      />
      <.chart_marker :if={@chart.put_wall_x} x={@chart.put_wall_x} label="Put wall" color="#ef4444" />
      <.chart_marker :if={@chart.max_pain_x} x={@chart.max_pain_x} label="Max pain" color="#a78bfa" />

      <g :for={tick <- @chart.ticks}>
        <line x1={tick.x} y1="320" x2={tick.x} y2="326" stroke="#71717a" />
        <text x={tick.x} y="342" text-anchor="middle" fill="#a1a1aa" font-size="11">
          {tick.label}
        </text>
      </g>
    </svg>
    """
  end

  defp chart_marker(assigns) do
    ~H"""
    <g>
      <line
        x1={@x}
        y1="24"
        x2={@x}
        y2="320"
        stroke={@color}
        stroke-width="1.5"
        stroke-dasharray="4 4"
      />
      <text x={@x + 5} y="18" fill={@color} font-size="11" font-weight="700">{@label}</text>
    </g>
    """
  end

  defp load_symbol(socket, symbol, preserve_enabled?) do
    provider = provider()

    case provider.expirations(symbol) do
      {:ok, [_expiration | _] = expirations} ->
        visible_expirations = visible_expirations(expirations)
        enabled_expirations = enabled_expirations(socket, visible_expirations, preserve_enabled?)

        socket
        |> assign(:expirations, expirations)
        |> assign(:visible_expirations, visible_expirations)
        |> assign(:enabled_expirations, enabled_expirations)
        |> load_chains(symbol, MapSet.to_list(enabled_expirations))

      {:ok, []} ->
        socket
        |> assign(:loading, false)
        |> assign(:error, :no_expirations)
        |> assign(:expirations, [])
        |> assign(:visible_expirations, [])
        |> assign(:enabled_expirations, MapSet.new())

      {:error, reason} ->
        socket
        |> assign(:loading, false)
        |> assign(:error, reason)
    end
  end

  defp enabled_expirations(socket, visible_expirations, true) do
    visible_expiration_set = MapSet.new(visible_expirations)

    enabled_expirations =
      socket.assigns.enabled_expirations
      |> MapSet.intersection(visible_expiration_set)

    if MapSet.size(enabled_expirations) > 0 do
      enabled_expirations
    else
      default_enabled_expirations(visible_expirations)
    end
  end

  defp enabled_expirations(_socket, visible_expirations, false) do
    default_enabled_expirations(visible_expirations)
  end

  defp load_chains(socket, _symbol, []), do: assign(socket, :summary, empty_summary())

  defp load_chains(socket, symbol, expirations) do
    case fetch_contracts(symbol, expirations) do
      {:ok, contracts} ->
        socket
        |> assign(:loading, false)
        |> assign(:error, nil)
        |> assign(:summary, Calculator.summarize(contracts))
        |> assign_update_timestamp(contracts)

      {:error, reason} ->
        socket
        |> assign(:loading, false)
        |> assign(:error, reason)
    end
  end

  defp fetch_contracts(symbol, expirations) do
    expirations
    |> Enum.sort(Date)
    |> Enum.reduce_while({:ok, []}, fn expiration, {:ok, contracts} ->
      case provider().chain(symbol, expiration) do
        {:ok, expiration_contracts} -> {:cont, {:ok, contracts ++ expiration_contracts}}
        {:error, reason} -> {:halt, {:error, {expiration, reason}}}
      end
    end)
  end

  defp empty_summary do
    %{
      rows: [],
      spot: nil,
      call_wall: nil,
      put_wall: nil,
      max_pain: nil,
      flip_point: nil,
      total_gex: 0.0
    }
  end

  defp assign_update_timestamp(socket, contracts) do
    case latest_data_updated_at(contracts) do
      nil ->
        socket
        |> assign(:last_updated_at, DateTime.utc_now())
        |> assign(:last_updated_label, "Received")

      updated_at ->
        socket
        |> assign(:last_updated_at, updated_at)
        |> assign(:last_updated_label, "Data updated")
    end
  end

  defp latest_data_updated_at(contracts) do
    contracts
    |> Enum.map(&Map.get(&1, :data_updated_at))
    |> Enum.reject(&is_nil/1)
    |> Enum.max(DateTime, fn -> nil end)
  end

  defp provider do
    Application.get_env(:gex, :market_data_provider, Gex.MarketData.Tradier)
  end

  defp provider_name do
    provider()
    |> Module.split()
    |> List.last()
  end

  defp normalize_symbol(symbol) do
    symbol
    |> to_string()
    |> String.trim()
    |> String.upcase()
    |> case do
      "" -> @default_symbol
      symbol -> symbol
    end
  end

  defp visible_expirations(expirations) do
    today = Date.utc_today()
    sorted = Enum.sort(expirations, Date)
    previous = sorted |> Enum.filter(&(Date.compare(&1, today) == :lt)) |> List.last()
    upcoming = sorted |> Enum.filter(&(Date.compare(&1, today) != :lt)) |> Enum.take(50)

    ([previous] ++ upcoming)
    |> Enum.reject(&is_nil/1)
  end

  defp default_enabled_expirations(expirations) do
    expirations
    |> upcoming_expirations()
    |> case do
      [first | _] -> MapSet.new([first])
      [] -> expirations |> Enum.take(1) |> MapSet.new()
    end
  end

  defp upcoming_expirations(expirations) do
    today = Date.utc_today()
    Enum.filter(expirations, &(Date.compare(&1, today) != :lt))
  end

  defp expiration_params(params) do
    Map.get(params, "expirations", Map.get(params, "expirations[]", []))
  end

  defp parse_expiration_list(expirations) when is_list(expirations) do
    expirations
    |> Enum.map(&Date.from_iso8601/1)
    |> Enum.flat_map(fn
      {:ok, date} -> [date]
      {:error, _reason} -> []
    end)
  end

  defp parse_expiration_list(_), do: []

  defp parse_count(count) do
    case Integer.parse(to_string(count)) do
      {count, _rest} -> count
      :error -> 1
    end
  end

  defp format_expiration_label(%Date{} = expiration) do
    Calendar.strftime(expiration, "%a %Y-%m-%d")
  end

  defp chart_model(summary) do
    rows = summary.rows
    min_strike = rows |> Enum.map(& &1.strike) |> Enum.min()
    max_strike = rows |> Enum.map(& &1.strike) |> Enum.max()
    max_abs_gex = rows |> Enum.map(&abs(&1.net_gex)) |> Enum.max()
    max_abs_curve = rows |> Enum.map(&abs(&1.cumulative_gex)) |> Enum.max()
    max_abs = max(max(max_abs_gex, max_abs_curve), 1.0)
    bar_width = max(3, 760 / max(length(rows), 1) * 0.72)

    scale_x = fn strike ->
      if min_strike == max_strike do
        430
      else
        52 + (strike - min_strike) / (max_strike - min_strike) * 808
      end
    end

    scale_y = fn value ->
      180 - value / max_abs * 145
    end

    bars =
      Enum.map(rows, fn row ->
        y = scale_y.(max(row.net_gex, 0))
        y_zero = scale_y.(0)
        y_negative = scale_y.(min(row.net_gex, 0))

        %{
          x: scale_x.(row.strike) - bar_width / 2,
          y: min(y, y_negative),
          width: bar_width,
          height: max(abs(y_zero - y), abs(y_negative - y_zero)),
          fill: if(row.net_gex >= 0, do: "#22c55e", else: "#ef4444")
        }
      end)

    %{
      bars: bars,
      curve_points:
        rows
        |> Enum.map(fn row -> "#{scale_x.(row.strike)},#{scale_y.(row.cumulative_gex)}" end)
        |> Enum.join(" "),
      ticks: ticks(rows, scale_x),
      spot_x: marker_x(summary.spot, min_strike, max_strike, scale_x),
      flip_x: marker_x(summary.flip_point, min_strike, max_strike, scale_x),
      call_wall_x: marker_x(summary.call_wall, min_strike, max_strike, scale_x),
      put_wall_x: marker_x(summary.put_wall, min_strike, max_strike, scale_x),
      max_pain_x: marker_x(summary.max_pain, min_strike, max_strike, scale_x)
    }
  end

  defp ticks(rows, scale_x) do
    rows
    |> Enum.take_every(max(div(length(rows), 5), 1))
    |> Enum.map(&%{x: scale_x.(&1.strike), label: format_level(&1.strike)})
  end

  defp marker_x(nil, _min, _max, _scale_x), do: nil

  defp marker_x(value, min, max, scale_x) do
    if value >= min and value <= max, do: scale_x.(value), else: nil
  end

  defp format_level(nil), do: "N/A"

  defp format_level(value) when is_number(value) do
    value
    |> Float.round(0)
    |> trunc()
    |> format_int()
  end

  defp format_updated_at(%DateTime{} = updated_at) do
    Calendar.strftime(updated_at, "%Y-%m-%d %H:%M:%S UTC")
  end

  defp format_int(value) when is_integer(value) do
    value
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/.{3}(?=.)/, "\\0,")
    |> String.reverse()
  end

  defp format_gex(value) when is_number(value) do
    cond do
      abs(value) >= 1_000_000_000 -> "#{Float.round(value / 1_000_000_000, 2)}B"
      abs(value) >= 1_000_000 -> "#{Float.round(value / 1_000_000, 2)}M"
      abs(value) >= 1_000 -> "#{Float.round(value / 1_000, 2)}K"
      true -> "#{Float.round(value, 2)}"
    end
  end
end
