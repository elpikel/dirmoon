defmodule Dirmoon.WelcomeEmails.Look do
  @moduledoc """
  The look of every email dirmoon sends (the Welcome Emails and the sign-in
  and email-change links of `Dirmoon.Accounts.UserNotifier`): the landing
  page's look, written the way email programs draw it: tables for
  the layout, every style inline, the system sans font with Inter named first,
  the moon mark as a PNG loaded by address and literal colour values. Email
  programs ignore style sheets, CSS variables, web fonts and inline SVG, and
  don't draw the dotted page background, so it is left out.

  This is the one place outside `assets/css/tokens.css` that holds colour
  values. Each equals the token of the same name, which a test checks.

  Every value is HTML-escaped before it is written into the page.
  """

  @colours %{
    page: "#FBFBFA",
    white: "#FFFFFF",
    ink: "#171A21",
    text: "#3D4246",
    text_muted: "#5C6166",
    line: "#E4E5E3",
    accent: "#B8F04A"
  }

  @font_stack "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif"
  @mark_size 32
  @button_radius "10px"

  @doc """
  The colours the emails use, keyed by the name of their token in
  `assets/css/tokens.css` (`text_muted` is `--text-muted`).
  """
  def colours, do: @colours

  @doc """
  The email's HTML: the page, the mark and wordmark, the white card holding
  the headline with its lime underline and the content blocks, and the muted
  footer, which ends with the stop link when `stop_url` is an address and
  has none when it is `nil`.

  `content` holds `subject`, `preheader`, `headline` (`lead` and
  `underlined`), `blocks` (`:paragraph`, `:subheading`, `:steps`, `:checks`,
  `:button`) and `footer`; `links` holds `app_url`, `stop_url` and `mark_url`.
  """
  def html(content, %{app_url: app_url, stop_url: stop_url, mark_url: mark_url}) do
    blocks = Enum.map_join(content.blocks, "\n", &block(&1, app_url))

    """
    <!DOCTYPE html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light">
    <meta name="supported-color-schemes" content="light">
    <title>#{escape(content.subject)}</title>
    </head>
    <body style="margin:0;padding:0;background-color:#{@colours.page};font-family:#{@font_stack};">
    <div data-part="preheader" style="display:none;max-height:0;overflow:hidden;opacity:0;mso-hide:all;">#{escape(content.preheader)}</div>
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#{@colours.page};font-family:#{@font_stack};">
    <tr>
    <td align="center" style="padding:32px 16px;">
    <table data-part="frame" role="presentation" width="600" cellpadding="0" cellspacing="0" border="0" style="width:100%;max-width:600px;font-family:#{@font_stack};">
    <tr>
    <td data-part="brand" style="padding:0 4px 20px;font-size:21px;line-height:#{@mark_size}px;font-weight:800;letter-spacing:-0.6px;color:#{@colours.ink};">
    <img src="#{escape(mark_url)}" width="#{@mark_size}" height="#{@mark_size}" alt="" style="display:inline-block;vertical-align:middle;border:0;margin-right:8px;">
    <span style="vertical-align:middle;">dirmoon</span>
    </td>
    </tr>
    <tr>
    <td data-part="card" style="background-color:#{@colours.white};border:1px solid #{@colours.line};border-radius:16px;padding:40px 32px;">
    <div data-part="content">
    #{headline(content.headline)}
    #{blocks}
    </div>
    </td>
    </tr>
    <tr>
    <td data-part="footer" style="padding:24px 4px 0;font-size:13px;line-height:20px;color:#{@colours.text_muted};">
    #{escape(content.footer)}
    #{stop_link(stop_url)}
    </td>
    </tr>
    </table>
    </td>
    </tr>
    </table>
    </body>
    </html>
    """
  end

  defp stop_link(nil), do: ""

  defp stop_link(stop_url) do
    ~s(<a href="#{escape(stop_url)}" style="color:#{@colours.text_muted};text-decoration:underline;">Stop these emails</a>)
  end

  defp headline(%{lead: lead, underlined: underlined}) do
    """
    <h1 data-part="headline" style="margin:0 0 24px;font-size:34px;line-height:42px;font-weight:800;letter-spacing:-1.2px;color:#{@colours.ink};">#{escape(lead)}
    <span data-part="underline" style="border-bottom:5px solid #{@colours.accent};">#{escape(underlined)}</span></h1>
    """
  end

  defp block(%{type: :paragraph, text: text}, _app_url) do
    ~s(<p style="#{paragraph_style()}">#{escape(text)}</p>)
  end

  defp block(%{type: :subheading, text: text}, _app_url) do
    ~s(<h2 style="margin:0 0 12px;font-size:18px;line-height:26px;font-weight:800;letter-spacing:-0.3px;color:#{@colours.ink};">#{escape(text)}</h2>)
  end

  defp block(%{type: :steps, items: items}, _app_url) do
    rows =
      items
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {item, number} ->
        """
        <tr>
        <td style="width:28px;padding:0 0 10px;vertical-align:top;font-size:16px;line-height:26px;font-weight:800;color:#{@colours.ink};">#{number}.</td>
        <td style="padding:0 0 10px;vertical-align:top;font-size:16px;line-height:26px;color:#{@colours.text};">#{escape(item)}</td>
        </tr>
        """
      end)

    """
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:0 0 6px;">
    #{rows}
    </table>
    """
  end

  defp block(%{type: :checks, items: items}, _app_url) do
    items
    |> Enum.with_index(1)
    |> Enum.map_join("\n", fn {%{question: question, answer: answer}, number} ->
      ~s(<p style="#{paragraph_style()}"><strong style="color:#{@colours.ink};">#{number}. #{escape(question)}</strong> #{escape(answer)}</p>)
    end)
  end

  defp block(%{type: :button, label: label}, app_url) do
    """
    <table data-part="button" role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 24px;">
    <tr>
    <td style="background-color:#{@colours.ink};border-radius:#{@button_radius};">
    <a href="#{escape(app_url)}" style="display:inline-block;padding:14px 24px;font-size:16px;line-height:20px;font-weight:600;color:#{@colours.white};text-decoration:none;border-radius:#{@button_radius};">#{escape(label)}</a>
    </td>
    </tr>
    </table>
    """
  end

  defp paragraph_style, do: "margin:0 0 16px;font-size:16px;line-height:26px;color:#{@colours.text};"

  defp escape(value), do: Plug.HTML.html_escape(value)
end
