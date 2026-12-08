defmodule LiveforgeWeb.Storybook do
  use PhoenixStorybook,
    otp_app: :liveforge,
    content_path: Path.expand("../../storybook", __DIR__),
    css_path: "/assets/storybook.css",
    js_path: "/assets/storybook.js",
    sandbox_class: "liveforge-story liveforge-ui",
    color_mode: true,
    font_awesome_css_path: "/assets/storybook-icons.css",
    compilation_mode: :eager
end
