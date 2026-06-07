defmodule GexWeb.DashboardLiveTest do
  use GexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Gex.MarketData.OptionContract

  defmodule StubProvider do
    @behaviour Gex.MarketData.Provider

    @impl true
    def expirations("SPX") do
      {:ok,
       [
         ~D[2026-06-05],
         ~D[2026-06-08],
         ~D[2026-06-09],
         ~D[2026-06-10],
         ~D[2026-06-11],
         ~D[2026-06-12],
         ~D[2026-06-15],
         ~D[2026-06-16],
         ~D[2026-06-17],
         ~D[2026-06-18],
         ~D[2026-06-19]
       ]}
    end

    def expirations("BAD"), do: {:error, :symbol_not_found}

    @impl true
    def chain("SPX", expiration) do
      {:ok,
       [
         %OptionContract{
           type: :call,
           strike: 5400.0,
           open_interest: call_oi(expiration, 5400.0),
           gamma: 0.010,
           underlying_price: 5425.0,
           contract_size: 100,
           expiration: expiration,
           symbol: "SPX",
           data_updated_at: ~U[2026-06-06 15:20:00Z]
         },
         %OptionContract{
           type: :call,
           strike: 5450.0,
           open_interest: call_oi(expiration, 5450.0),
           gamma: 0.020,
           underlying_price: 5425.0,
           contract_size: 100,
           expiration: expiration,
           symbol: "SPX",
           data_updated_at: ~U[2026-06-06 15:20:02Z]
         },
         %OptionContract{
           type: :put,
           strike: 5400.0,
           open_interest: put_oi(expiration, 5400.0),
           gamma: 0.015,
           underlying_price: 5425.0,
           contract_size: 100,
           expiration: expiration,
           symbol: "SPX",
           data_updated_at: ~U[2026-06-06 15:20:01Z]
         },
         %OptionContract{
           type: :put,
           strike: 5350.0,
           open_interest: put_oi(expiration, 5350.0),
           gamma: 0.012,
           underlying_price: 5425.0,
           contract_size: 100,
           expiration: expiration,
           symbol: "SPX",
           data_updated_at: ~U[2026-06-06 15:20:03Z]
         }
       ]}
    end

    defp call_oi(~D[2026-06-08], 5400.0), do: 250
    defp call_oi(~D[2026-06-08], 5450.0), do: 10
    defp call_oi(_expiration, 5400.0), do: 100
    defp call_oi(_expiration, 5450.0), do: 300

    defp put_oi(~D[2026-06-08], 5350.0), do: 50
    defp put_oi(~D[2026-06-08], 5400.0), do: 500
    defp put_oi(_expiration, 5350.0), do: 400
    defp put_oi(_expiration, 5400.0), do: 250
  end

  test "renders dashboard shell without querying until load", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/")

    assert html =~ "SPX Gamma Exposure"
    assert html =~ "Real market data"
    assert html =~ "No gamma data available"
    refute html =~ "Fri 2026-06-05"
    refute html =~ "Data updated 2026-06-06 15:20:03 UTC"
  end

  test "load form exposes immediate loading feedback", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#symbol-form button[phx-disable-with='Loading...']")
    assert has_element?(view, "#load-status")
  end

  test "load fetches expirations and gamma dashboard", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html =
      view
      |> form("#symbol-form", %{symbol: "SPX"})
      |> render_submit()

    assert html =~ "Flip Point"
    assert html =~ "Call Wall"
    assert html =~ "Put Wall"
    assert html =~ "Max Pain"
    assert html =~ "Gamma Curve"
    assert html =~ "Real market data"
    assert html =~ "Fri 2026-06-05"
    assert html =~ "Mon 2026-06-08"
    assert html =~ "Next 7"
    assert html =~ "Next 30"
    assert html =~ "Data updated 2026-06-06 15:20:03 UTC"
    assert html =~ "5,450"
  end

  test "does not schedule automatic refresh polling", %{conn: conn} do
    {:ok, _view, _html} = live(conn, ~p"/")

    refute_receive :refresh, 20
  end

  test "date checkboxes update enabled count without querying", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> form("#symbol-form", %{symbol: "SPX"})
    |> render_submit()

    html =
      view
      |> form("#expiration-form", %{"expirations" => ["2026-06-05", "2026-06-08"]})
      |> render_change()

    assert html =~ "2 expirations enabled"
    assert html =~ "Call Wall"
    assert html =~ "5,450"
  end

  test "load aggregates enabled expirations", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> form("#symbol-form", %{symbol: "SPX"})
    |> render_submit()

    view
    |> form("#expiration-form", %{"expirations" => ["2026-06-05", "2026-06-08"]})
    |> render_change()

    html =
      view
      |> form("#symbol-form", %{symbol: "SPX"})
      |> render_submit()

    assert html =~ "2 expirations enabled"
    assert html =~ "Call Wall"
    assert html =~ "5,400"
  end

  test "quick filter selects the next seven available dates without querying", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> form("#symbol-form", %{symbol: "SPX"})
    |> render_submit()

    html = render_click(view, "select_expiration_range", %{"count" => "7"})

    assert html =~ "7 expirations enabled"
    assert html =~ "Fri 2026-06-05"
    assert html =~ "Tue 2026-06-16"
    assert html =~ "Call Wall"
    assert html =~ "5,450"
  end

  test "submitting an unavailable symbol shows provider error", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    html =
      view
      |> form("#symbol-form", %{symbol: "BAD"})
      |> render_submit()

    assert html =~ "Provider error"
    assert html =~ "symbol_not_found"
  end
end
