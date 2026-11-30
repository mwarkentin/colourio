# colourio

Turn a single line of pixels from any image into a colour-stripe wallpaper.

**Live at <https://colourio.michaelwarkentin.com/>**

Move over the source image to pick a row (or column) of pixels; colourio
stretches it across the whole output. Click to lock the line, then download
the result as a PNG, save snapshots, copy palette colours, or copy the line as
a CSS gradient.

## Running

It's a static page with no dependencies or build step. Serve the folder over
http so the bundled sample image can be read:

```sh
python3 -m http.server
```

Then open <http://localhost:8000>. Opening `index.html` directly works too,
but you'll need to load your own image (drop, paste, or browse).

### Tests

```sh
node --test "test/*.test.mjs"
```

`test/machine.test.mjs` covers the state machine helper. The browser tests in
`test/app.browser.test.mjs` drive the real page in headless Chromium; they
need Playwright (`npm install --no-save playwright`, then
`npx playwright install chromium`) and are skipped without it, except in CI.
`.github/workflows/site.yml` runs both on every change to the site.

## State machines

The flows that take several steps or wait on async work are small state
machines built with `machine.js`: a table of states and the events each one
accepts, plus an `enter` function that sets up the page for the new state.
Each machine's state is on `<html>` as a `data-*` attribute, so you can watch
it in devtools, style with it, and wait on it in tests
(`html[data-print="uploading"]`). `window.colourioMachines` lists them, each
with its last 20 transitions in `history`.

| Machine (`data-*`) | File | States |
| --- | --- | --- |
| `workspace` | `app.js` | `empty` → `sampling` ⇄ `cropping` |
| `image` | `app.js` | `idle` ⇄ `loading` |
| `share` | `app.js` | `closed` → `preparing` → `ready` |
| `print` | `print.js` | `closed` → `choosing` → `rendering` → `demoReady`, or `uploading` → `ready` / `uploadFailed`; `renderFailed` |
| `wallpapers` | `wallpapers.js` | `closed` → `rendering` → `zipping` → `ready`; `failed`, `empty` (nothing ticked) |

The tables in the code are the full story; the rules they follow:

- **Only the newest request counts.** Async work takes a `guard()` when it
  starts and reports through it, so a result that arrives after the user has
  moved on is dropped: an image that finishes loading after another was
  chosen, a print upload for a product no longer picked, a session file or
  wallpaper made for a dialog that has since closed. Picking a snapshot or
  applying a crop also cancels an image still loading.
- **Closing a dialog** in any way (button, Escape, backdrop) sends `CLOSE`
  from its `close` event, and starts it over next time.
- **An event the current state doesn't allow is a bug.** It's ignored,
  logged to the console as `[colourio] <machine>: <event> ignored in state
  <state>` and sent to telemetry; the browser tests fail on it. A table that
  names a state that doesn't exist throws when the page loads.

Some state is simple enough to stay as it is:

- **The sampled line** is following the pointer or locked (`state.locked`,
  shown by the lock button's `aria-pressed`). A drag (`drag` in `app.js`)
  remembers whether it started locked, so a plain click toggles the lock and
  a drag or touch always locks.
- **A crop drag** moves, resizes or draws the box (`cropper.drag.mode`).
- **The drop overlay** shows while files are dragged over the page
  (`dragDepth` counts nested `dragenter`s).
- **Telemetry's SDK** is `off`, `loading`, `ready` or `failed`
  (`colourioTelemetry.status`); calls made while it's loading are queued.

## Deploying

Every push to `master` builds the site with `site/build.sh` and deploys it
twice: to `colourio-site`, a Cloudflare Worker with only static assets
(`site/wrangler.toml`), through `.github/workflows/deploy.yml`, and to GitHub
Pages through `.github/workflows/pages.yml`. Only the files the page needs are
published; add any new site files to `site/build.sh`. You can also run either
workflow by hand from the Actions tab.

**Moving to Workers.** The site is moving from GitHub Pages to
`colourio-site`, the way games.michaelwarkentin.com did. The Worker has no
`workers.dev` address and answers only through a route on
`colourio.michaelwarkentin.com`, which mwarkentin/infra makes along with the
proxied DNS record (`worker_domains.tf`, `dns_michaelwarkentin.tf`). Keep
`routes` out of `site/wrangler.toml`, so wrangler leaves that route alone.
Once the route is live, Pages keeps deploying the same build behind it for a
week or two, so moving back is one infra change: making the record DNS-only
again. After that, `pages.yml` can go.

Turning Pages off also ends GitHub's redirect from the old
`mwarkentin.github.io/colourio/` links (see Address). Keep Pages on, with its
custom domain, for as long as those links matter.

To roll back a bad deploy without a new commit:

```sh
cd site
npx wrangler@4.151.0 deployments list    # each version's message is its commit
npx wrangler@4.151.0 rollback <version-id> --message "Back to <commit>"
```

The print upload Worker in `worker/` deploys separately, through
`.github/workflows/worker.yml`; see [worker/README.md](worker/README.md).

### Address

colourio answers at `colourio.michaelwarkentin.com`. The domain is set in the
repo's Settings → Pages (with a custom Actions workflow GitHub reads it there
and ignores a `CNAME` file), and its DNS record, a CNAME to
`mwarkentin.github.io`, is in mwarkentin/infra (`dns_michaelwarkentin.tf`):
DNS-only while Pages serves the site, proxied once the Worker does.
GitHub redirects the old `mwarkentin.github.io/colourio/` links to it, query
strings and `#fragments` included, so old share links still open.

The address appears in three places to change together if it moves again:
the canonical link, `og:url` and `og:image` at the top of `index.html`
(`telemetry.js` and `analytics.js` read the canonical link to tell the live
site from a copy), and `ALLOWED_ORIGINS` in `worker/wrangler.toml`.

### Previews

Every pull request gets its own copy of the site at
`https://pr-<number>-colourio-preview.mwarkentin.workers.dev`, built from
its branch merged with `master`, so it can be tried (on a phone too) before
merging. The **Preview** workflow (`.github/workflows/preview.yml`) makes it
on each push, comments on the pull request with its link (one comment, kept
up to date), and deletes it when the pull request closes.

- **Hosting:** a [Worker Preview](https://developers.cloudflare.com/workers/previews/)
  of `colourio-preview` (`preview/wrangler.toml`), a Worker with nothing but
  static assets, the same way the games site does its previews. It's never
  deployed to production, and `wrangler preview` makes it on first use, so
  nothing about it lives in mwarkentin/infra.
- **What's in it:** every top-level `.html`, `.js`, `.css`, `.jpg`,
  `.jpeg`, `.png`, `.svg` and `.webmanifest` file plus `samples/`, matched by pattern rather than by
  `site/build.sh`'s list, so new files appear without being added anywhere.
  `preview/mark.py` then points the link-preview tags at the preview, starts
  the title with "PR <number> · ", marks the page `noindex`, and adds a strip
  across the top linking to the pull request.
- **Apart from the live site:** each preview is its own origin, so its
  storage is its own. Telemetry and analytics only run where the page's
  canonical link names the current origin, and `mark.py` leaves that link on
  the live site, so they stay off. The prints Worker only accepts uploads from the origins in its
  `ALLOWED_ORIGINS`, so ordering a print from a preview ends with the print
  file to download rather than a Zazzle link.
- **Credentials:** the same `CLOUDFLARE_API_TOKEN` secret and
  `CLOUDFLARE_ACCOUNT_ID` variable as the prints Worker's deploy: the
  `colourio-prints-deploy` token from `colourio.tf` in mwarkentin/infra, which
  can upload Workers. Pull requests from forks get no secrets and no preview.

### Link previews

The Open Graph and Twitter card tags in `index.html` give links to colourio
a title, description and `og-image.jpg` (1200×630) in Slack, iMessage,
Bluesky, Mastodon, Threads, Reddit and Pinterest. The image is the Cosmic
Cliffs sample beside the stripes from one of its rows. `og:url` and
`og:image` must be absolute (see [Address](#address)).

### Home screen

`manifest.webmanifest` lets people add colourio to their home screen on
Android and iOS, where it opens without the browser's address bar. Its icons
are drawn from `icon.svg`, the favicon's stripes: `icon-192.png`,
`icon-512.png`, a maskable `icon-maskable-512.png` with the stripes inside
the safe zone, and `apple-touch-icon.png` for iOS. If the stripes change,
redraw the PNGs from the SVG and add any new file to `site/build.sh`. There's no
service worker, so the app still needs a connection.

## Sharing

**Share** offers two ways to pass a session on. Neither uploads anything.

**Link** (copied, or the share sheet on phones). Everything lives in the link's
`#fragment`:

- **Samples** are shared by id along with the crop, line position, thickness,
  direction, blend and output size, so the link reopens the whole session
  exactly.
- **Your own images** can't fit in a link, so it carries the sampled line
  instead (up to 1024 colours, about 4 KB) plus the output size. The recipient
  gets the same stripes, palette and download, but not your photo.

**Photo with session.** A JPEG of the current (cropped) image, up to 2048px,
with the session's settings stored in a JPEG comment: direction, blend,
thickness, line position, output size and any sample credit. Where the browser
can share files (Safari, Chrome on Android and Windows) it goes to the share
sheet, so AirDrop, Messages or Mail can send the photo directly; elsewhere it
downloads. Dropping, pasting or opening the file in colourio restores the
session, and anywhere else it's an ordinary photo. Re-encoding drops the
original photo's metadata, such as GPS location. Chat apps that recompress
photos may strip the settings; the photo still opens.

To see what a session file holds, use **What's saved in the file?** in the
Share dialog before sending, or **View saved data** under the image after
opening one. Both show the settings in plain language plus the raw data, which
is also readable outside colourio, for example with
`identify -format "%c" file.jpg` (ImageMagick) or `exiftool -Comment file.jpg`.

## Wallpapers

**Wallpapers** makes the current stripes in the shape of each kind of screen:
the screen you're on, iPhone, Android phone, iPad (square, so it fits either
way up), MacBook, 16:9 desktop and 21:9 ultrawide. Each is as big as the
largest screen of its kind, so smaller ones scale it down instead of cropping
off the ends of the gradient. On a computer they download as one ZIP (or a
single PNG); on a phone only that phone's wallpaper is ticked, and it goes to
the share sheet so it can be saved to Photos. The sizes live in `DEVICES` at
the top of `wallpapers.js`.

## Telemetry

`telemetry.js` sends errors, performance traces, session replays, logs and
metrics to Sentry, like the games site. It does nothing until `SENTRY_DSN` is set, and only runs
at the address in `index.html`'s canonical link, so local previews send nothing. It loads
Sentry's SDK from `browser.sentry-cdn.com`, pinned to a version with an
integrity hash, and the deploy workflow stamps each release with its commit.

Replays cover 10% of sessions and every session with an error. People load
their own photos, so replays never record them: canvases and images are
blocked and canvas recording isn't loaded, leaving grey boxes in their place.
File names are masked (elements with `sentry-mask`, and `download`
attributes), inputs are masked by default, and no user details or IP addresses
are sent. Keep new photo or file-name UI covered by those rules.

App code reports through `window.colourioTelemetry` (`count`, `distribution`,
`info`, `warn`, `error` and `timer`), which exists even when Sentry doesn't load,
so it's safe to call anywhere. What it records:

- **Print funnel:** dialog opened, print file created or failed, uploaded or
  failed, and Zazzle opened, by product, plus print file size and how long
  rendering and uploading take. Upload and print-file failures are sent as
  errors.
- **Images:** where each image came from (`default`, `gallery`, `surprise`,
  `file_picker`, `drop`, `paste`, `share_link`), its size in megapixels, and
  how long loading takes.
- **Features:** samples chosen, settings changed, crops, snapshots, palette and
  CSS copies, PNG downloads by size, wallpapers by screen and how they were
  saved (ZIP, PNG or share sheet), and shares by method (link copied or
  through the share sheet, session file shared or downloaded).
- **Warnings** (Sentry logs): images that fail to load or aren't images,
  invalid share links, unrecognised session files, clipboard failures and share
  sheet failures. Cancelling the share sheet is counted, not logged.
- **Capabilities:** once per page load, whether the browser can share files
  and links.

Log and metric attributes may only be numbers, booleans or short identifiers
from a fixed set, such as `source: "upload"` or `size: "1920x1080"`. Anything
else, such as a file name or URL, is dropped before sending, and a
`beforeSendLog`/`beforeSendMetric` hook does the same as a backstop. Pointer
moves, individual renders and slider steps aren't recorded.

It reports to the `colourio` project in Sentry. To point it elsewhere, or turn
it off, change or empty `SENTRY_DSN`. The DSN is safe to publish.

### Feedback

The footer's "Send feedback" link (`data-feedback`) goes to this repo's issue
forms (`.github/ISSUE_TEMPLATE/`). With JavaScript, `feedback.js` opens
`#feedbackDialog` instead:

- **Once Sentry has loaded,** it's a form that sends the message and an
  optional email to Sentry's User Feedback with the last minute of the replay
  (`Sentry.captureFeedback`, in every CDN bundle). The replay keeps the rules
  above, so photos are never in it, and the form's fields are masked.
- **Either way,** it links to the Bug and Idea forms, filled in through the
  URL by their fields' ids: the device and browser, and details (the address
  without its query string or fragment, which hold share links' colours, the
  image's size, the settings, the window, the version and the user agent).
  Never the photo or its file name. From the Sentry form, the links also
  carry what was typed and the replay's id, and send the replay so far.

Keep the fields `feedback.js` fills in and the forms' ids the same.

## Analytics

`analytics.js` counts page views with
[Counterscale](https://counterscale.dev), the same self-hosted analytics as the
tools and games sites, under the site ID `colourio` at
`stats.michaelwarkentin.com`. It's separate from telemetry and, like it, only
runs at the address in `index.html`'s canonical link, so local previews send
nothing.

What it sends, once per page load:

- The page's path, which is always `/`.
- Where the visitor came from, as an origin only (`https://example.com`).
  Moves within colourio count as no referrer.
- Counterscale adds the browser and device from the user agent, and the
  country Cloudflare works out from the IP address, which it doesn't keep.

What it doesn't send: the query string or the `#fragment`, so nothing from a
share link (sample, line, crop or sampled colours) leaves the browser; the
full referrer URL; `utm_` or `ref` parameters; or anything about images,
settings or clicks. It sets no cookies.

The tracker, `@counterscale/tracker`, is loaded from jsDelivr pinned to a
version with an integrity hash; the script fetches it so the browser checks
the hash, then imports it. Keep it on the version the Counterscale install
runs. To update, change the version in `TRACKER.src` and the hash in
`TRACKER.integrity` together, getting the hash with:

```sh
curl -s https://cdn.jsdelivr.net/npm/@counterscale/tracker@<version>/dist/module/index.js \
  | openssl dgst -sha384 -binary | openssl base64 -A
```

and prefix it with `sha384-`.

## Samples

**Samples** opens a gallery of images with striking palettes, filterable by
Art, Space and Photo. Choosing one loads it, and a credit line under the
source links back to where it came from. The images live in `samples/`
(about 1600px, with thumbnails in `samples/thumbs/`), and `samples/catalog.js`
lists each one with its title, credit, palette and source.

- **Art:** public-domain paintings and prints from
  [The Met's Open Access collection](https://www.metmuseum.org/hubs/open-access)
  (CC0) and [Wikimedia Commons](https://commons.wikimedia.org/) (public domain).
  Frames and paper margins are cropped off so they don't become stripes.
- **Space:** NASA imagery. Photos taken by astronauts are public domain; the
  Webb and JPL images are free to use with the credit shown.

To add a sample, put a JPEG (about 1600px on the long side) in `samples/`, a
thumbnail (about 480px) in `samples/thumbs/`, and an entry in
`samples/catalog.js`. Use only images whose licence allows reuse, and fill in
`source`, `url` and `license`. The first entry is the image that loads on
startup.

## Prints (Zazzle)

**Order a print** asks for a material (Poster, Canvas, …) and then a shape
within it (Portrait 3:4, Square 1:1, …); buyers pick the size on Zazzle. It
renders the current stripes as a print-resolution PNG for that
product, uploads it so Zazzle can fetch it, and opens Zazzle's product
page with the image on it. Zazzle handles checkout, printing and shipping, and
referred sales earn through your Zazzle Ambassador account. The dialog tells
buyers that colourio earns a commission on orders.

Out of the box it runs in **demo mode**: nothing is uploaded, and the dialog
shows the print file and the Zazzle link it would open. To go live, follow
Zazzle's [Create-a-Product API guide](https://www.zazzle.com/api) and fill in
`CONFIG` at the top of `print.js`:

1. **Zazzle account:** sign up, join the
   [Ambassador Program](https://www.zazzle.com/my/associate/associate)
   (formerly the Associates Program) and
   [accept the API terms](https://www.zazzle.com/my/associate/create_a_product_api_signup).
   Put your member account ID in `zazzle.memberId` (an 18-digit number).
2. **Keep links self-promotional:** leave `zazzle.ambassadorId` blank. Set
   `zazzle.trackingCode` (colourio uses `colourio`) to see colourio's sales in
   your referral reports. See [Commission](#commission) below.
3. **Declare the image domain** (step 5) on the
   [domains page](https://www.zazzle.com/my/ambassador/domains): the Worker's
   domain, `prints.michaelwarkentin.com`. Zazzle refuses images from
   undeclared domains.
4. **Store and templates:** [create a store](https://www.zazzle.com/my/store/create),
   then for each product make a design with an image placeholder the same shape
   as the product. Turn on **Make this a template object**, note its **URL
   Parameter Name** (default `image1`, goes in `imageParam`), and set fit/fill to
   **Fill**. Choose **Done → Sell It** and set **Make product a template** to
   Yes. Copy the 18-digit number at the end of the product's URL into
   `productId`. Each shape needs its own template: a template set to another
   size crops the image to its own shape and then stretches it. Templates
   can't be edited once posted, so test one before making the rest. A canvas's design area includes the part that wraps round the
   frame, so give its product a `wrap` (in inches): colourio then adds that
   much on every side, mirrored from the stripes, so the whole design shows on
   the front. Check it in RealView with a test image that has a border.
5. **Image hosting:** Zazzle fetches the image from a public URL, so
   colourio first uploads it to its own Cloudflare Worker, which keeps files
   in R2. It checks every upload, limits uploads per visitor and deletes
   files after a year. Its bucket, expiry rule and deploy token are managed
   in [mwarkentin/infra](https://github.com/mwarkentin/infra)
   (`colourio.tf`), and this repo's **Prints worker** workflow deploys it;
   see [worker/README.md](worker/README.md). It answers at its custom
   domain, `https://prints.michaelwarkentin.com` (managed in infra's
   `worker_domains.tf`), which is set in `printsUrl`. Its `workers.dev`
   address still answers too. While `printsUrl` is empty, the dialog stays
   in demo mode.
6. **Add it to the dialog:** each template is one entry in
   `CONFIG.products`: `{ id, material, width, height, productId, imageParam }`,
   plus `wrap` for a canvas. `id` is a short unique name, used in file names
   and telemetry. `material` is the name the dialog shows (`'Poster'`,
   `'Canvas'`, `'Metal'`, …). `width` and `height` are the template's
   placeholder in inches; the dialog shows only the shape they make
   (Portrait, Landscape or Square, and the ratio), since buyers choose the
   size on Zazzle. The dialog groups products by `material`, in the order
   each first appears, and lists a material's shapes in order, each with a
   thumbnail. So a new shape, or a whole new material, is one new entry.
   Sizes on Zazzle with another ratio (16×20 is 4:5, but 18×24 is 3:4) crop
   and stretch, so each ratio needs its own template. Every print file fills
   the 16 megapixel cap (`maxPixels`) whatever its shape, so it stays as
   sharp as it can at the bigger sizes buyers can pick: about 96 ppi at
   36×48 in. A canvas's `wrap` is fixed in inches, so it fits the frame
   depth of the template's own size.
7. **Test:** generate a link and compare it with Zazzle's
   [link builder](https://www.zazzle.com/my/associate/create) (Create a
   Template Link).

The link follows the guide's 1-to-1 template format:
`https://www.zazzle.com/api/create/at-{memberId}?ax=Linkover&pd={productId}&ed=true&ic={image code}&t_image1_iid={encoded image URL}`.
`rf` and `tc` are added only if `ambassadorId` or `trackingCode` is set. Once live, the dialog also
shows Zazzle's RealView mockup of the product. If an upload fails, the print
file can still be downloaded and the dialog offers to try the upload again. Products without a `productId`
stay in demo mode, so you can go live one product at a time.

### Commission

Under Zazzle's
[Ambassador Program Agreement](https://www.zazzle.com/terms/ambassadors_agreement)
(effective April 2025), the link type sets the rate. For Wall Art & Décor,
**Self-Promotion Links** to your own products, including Create-a-Product API
pages, earn 40% of net sales (royalty plus commission). The agreement says a
link carrying your Ambassador ID (`?rf=…`) counts as a **Cross-Promotion
Link**, which earns only 15%, so colourio leaves `rf` out.

Zazzle Developer Support (api.help@zazzle.com) confirmed in November 2026:

- **Direct traffic** to your own product, store or category pages is
  attributed to you, and qualifies as Self-Promotion, with or without `rf`.
  The exception: if the shopper was already attributed to another channel in
  the 14 days before following your link, you don't get the sale.
- **Tracking codes** (`tc`) don't change the referral type, so colourio sends
  `tc=colourio` to show its sales in your referral reports. It also sends the
  image code (`ic`), which feeds your royalty history.
- **Product options** in links, such as `size=12x16`, are supported: they
  choose what the shopper sees when the page opens.
- **Terms:** shoppers agree to Zazzle's terms when they buy. Zazzle wouldn't
  advise on anything beyond that.

See the
[commission table](https://www.zazzle.com/hc/article/ambassador_referral_commissions_creator_royalties-30810357489175)
and the
[Ambassador Program FAQ](https://www.zazzle.com/hc/article/ambassador_program_faqs_creator-37460907460631)
for current rates and rules.

Other terms worth knowing:

- **No prices** on your site: Zazzle sets and changes them.
- **Brand use:** no paid ads or keyword bids on "Zazzle", no "Zazzle" in a
  domain, no implied partnership, and logos only under Zazzle's trademark
  guidelines.
- **Disclosure:** the print dialog says colourio earns a commission. Keep it
  if you change the dialog.
- **Payouts** are on net sales (excluding shipping, tax and refunds) after
  delivery and payment, tracked by a 45-day cookie. Your own test orders may
  not earn anything.
- **Royalties** above the standard rate can incur Excess Royalty Fees; see the
  Creator License Agreement before raising yours.
- **Terms** can change on 48 hours' notice, and violations can forfeit earned
  commissions.

## Nanoleaf

`nanoleaf/nanoleaf.mjs` shows a colourio gradient on Nanoleaf lights, such as
a Skylight: click **Copy CSS**, then run
`node nanoleaf/nanoleaf.mjs send` on a computer on the same Wi-Fi. Each panel
gets the average colour of its stretch of the gradient, or with `--drift` the
gradient flows along the panels. With `--save NAME`, the scene is saved on
the lights and in a numbered library on your computer: `play 1` (or
`play NAME`) shows it again on any panels, and `sync` puts every saved scene
back on the lights after a reset. See [nanoleaf/README.md](nanoleaf/README.md)
to pair it with your lights.

## Controls

- **Hover** to sample, **click** to lock / unlock (drag on touch screens)
- **↑ ↓** (or **← →**) nudge the locked line, **Shift** for 10px steps
- **S** saves a snapshot; click a snapshot's label to restore its position and settings
- **Drop** or **paste** an image anywhere to load it
- **Share** copies a link to the session, or sends the photo with the session saved inside it
- **Crop** (next to the lock) trims the source: drag the box or its handles, or drag
  on the image to draw a new box; pick an aspect ratio; **Enter** applies, **Esc** cancels.
  Cropping isn't destructive, so you can reopen it and widen the box again
