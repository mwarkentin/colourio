#!/usr/bin/env bash
# Collects the live site into _site/, for both deploys: GitHub Pages
# (.github/workflows/pages.yml) and the colourio-site Worker
# (.github/workflows/deploy.yml, site/wrangler.toml). Run from the repo root.
# Only the files the page needs are published; add any new site file here.
#
# The release stamped for telemetry is the commit, from GITHUB_SHA in
# Actions or git otherwise.
set -euo pipefail

sha="${GITHUB_SHA:-$(git rev-parse HEAD)}"

rm -rf _site
mkdir _site
cp index.html telemetry.js analytics.js machine.js app.js print.js wallpapers.js gallery.js feedback.js style.css sample-image.jpeg og-image.jpg manifest.webmanifest icon.svg icon-192.png icon-512.png icon-maskable-512.png apple-touch-icon.png _site/
cp -r samples _site/

# Pages lets browsers cache files for 10 minutes; versioning the asset URLs
# stops new HTML from loading a stale stylesheet or script. (The Worker has
# browsers revalidate every file, so it doesn't need this, but it's harmless.)
sed -i -E "s/(href=\"[^\"]+\.css|src=\"[^\"]+\.js)\"/\1?v=${sha::8}\"/g" _site/index.html
grep -qE "\.(css|js)\?v=" _site/index.html

# Tells Sentry which commit each error or replay came from.
sed -i -E "s/<script src=\"telemetry\.js/<script data-release=\"${sha}\" src=\"telemetry.js/" _site/index.html
grep -qE "data-release=\"[0-9a-f]{40}\" src=\"telemetry\.js" _site/index.html
