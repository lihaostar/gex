defmodule GexWeb.PageController do
  use GexWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
