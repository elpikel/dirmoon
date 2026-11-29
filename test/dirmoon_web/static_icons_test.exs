defmodule DirmoonWeb.StaticIconsTest do
  use DirmoonWeb.ConnCase, async: false

  test "the icons are served under their plain names", %{conn: conn} do
    for {path, type} <- [
          {"/favicon.ico", "image/vnd.microsoft.icon"},
          {"/favicon.svg", "image/svg+xml"},
          {"/apple-touch-icon.png", "image/png"}
        ] do
      conn = get(conn, path)

      assert conn.status == 200
      assert [^type | _] = get_resp_header(conn, "content-type")
    end
  end

  test "an icon is served under a fingerprinted name too, the form production pages link to", %{conn: conn} do
    static_dir = Application.app_dir(:dirmoon, "priv/static")

    for {original, fingerprinted} <- [
          {"favicon.ico", "favicon-00000000000000000000000000000000.ico"},
          {"favicon.svg", "favicon-00000000000000000000000000000000.svg"},
          {"apple-touch-icon.png", "apple-touch-icon-00000000000000000000000000000000.png"}
        ] do
      copy = Path.join(static_dir, fingerprinted)
      File.cp!(Path.join(static_dir, original), copy)
      on_exit(fn -> File.rm(copy) end)

      conn = get(conn, "/" <> fingerprinted)

      assert conn.status == 200
      assert conn.resp_body == File.read!(Path.join(static_dir, original))
    end
  end
end
