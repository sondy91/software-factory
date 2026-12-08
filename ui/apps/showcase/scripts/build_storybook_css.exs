source = File.read!("priv/static/assets/app.css")
# CSS custom-property registrations must stay outside the scoped canvas rules.
registrations =
  Regex.scan(~r/@property\s+[^\{]+\{[^}]*\}/, source) |> List.flatten() |> Enum.join("\n")

css =
  Regex.replace(~r/@property\s+[^\{]+\{[^}]*\}/, source, "")
  |> String.replace(":root", ":scope")
  |> String.replace(":host", ":scope")
  |> String.replace(".liveforge-story", ":scope")

light =
  "--bg:#fafafa;--surface:#fff;--raised:#f4f4f5;--line:#d4d4d4;--text:#171717;--muted:#626262;--accent:#171717;--accent-ink:#fafafa;--amber:#8b5812;--danger:#ad3333;color-scheme:light;"

File.write!(
  "priv/static/assets/storybook.css",
  registrations <>
    "\n@scope (.liveforge-story) {\n" <>
    css <>
    "\n:scope {color:var(--text);background:var(--bg);padding:20px;}\n@layer liveforge { :scope:not(.dark) {" <>
    light <> "} }\n}"
)
