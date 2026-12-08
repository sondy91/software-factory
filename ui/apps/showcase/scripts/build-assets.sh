#!/usr/bin/env sh
set -eu
# Match the exact clients to the server packages. npm ci supplies build-only tools.

../../node_modules/.bin/tailwindcss -i assets/styles/app.css -o priv/static/assets/app.css --minify
../../node_modules/.bin/esbuild assets/petal.js --bundle --minify --format=iife --target=es2020 --outfile=priv/static/assets/petal.js
cp ../../vendor/phoenix/priv/static/phoenix.min.js priv/static/assets/phoenix.min.js
cp ../../vendor/phoenix_live_view/priv/static/phoenix_live_view.min.js priv/static/assets/phoenix_live_view.min.js
cp assets/app.js priv/static/assets/app.js

cp assets/hooks.js priv/static/assets/hooks.js
cat priv/static/assets/petal.js assets/hooks.js > priv/static/assets/storybook.js
printf "\nwindow.storybook = {Hooks: {...window.LiveforgePetalHooks, ...window.LiveforgeHooks}};\n" >> priv/static/assets/storybook.js
elixir scripts/build_storybook_css.exs
