# Architecture

MockFrame is a pnpm workspace monorepo with two packages.

## `src/package` — the published library (`react-mockframe`)

- `src/index.ts` — re-exports the public API from `MockFrame.tsx`.
- `src/MockFrame.tsx` — `MockFrame` (predefined devices) and `CustomMockFrame`
  (configurable bezel/radius/colors). Per-device "anatomy" (notch, dynamic
  island, antennas, shadows) is rendered via the `DeviceAnatomy` /
  `DevicePostAnatomy` lookup maps.
- `src/DeviceOptions.ts` — the single source of truth: one `defineDevice(...)`
  entry per device (CSS class, colors, landscape support, default size). The
  `MockFrameProps` discriminated union is generated from this object.
- `src/helper.ts` — TypeScript utilities (`KeysOfType`, `OmitFieldByType`,
  `OptionField`, `Compute`) that turn `DeviceOptions` into type-safe props:
  `color` is required only for devices that have colors; `landscape` exists
  only for devices that support it.
- `css/mockframe.css` — nested source CSS (adapted from Marvel devices.css).
- `scripts/` — `build-css.js` (lightningcss → expanded + minified, with the
  nesting down-compiled for older browsers), `build-css-modules.js` (splits the
  CSS into per-family bundles; the build fails if a device in `DeviceOptions`
  has no family or no CSS block), `gen-readme.js` (copies the root README into the
  package before publish).

**Build:** `tsup` emits CJS + ESM + `.d.ts`; lightningcss emits the stylesheets.

## `src/website` — the demo site (`react-mockframe-example`)

Vite + React + Tailwind v4 single-page app. Imports the library from source via
a Vite alias; imports the built CSS from `../package/dist/styles`.

## Testing

Vitest (jsdom) for render tests; `expectTypeOf` + `@ts-expect-error` JSX type
tests guard the discriminated-union API. Run with
`pnpm --filter react-mockframe test` (runtime + typecheck in one pass).

## Hosting the demo site

`https://mockframe.matterdevelopment.com` is the Cloudflare Worker `mockframe-site` (Static Assets only, no Worker
code), on a Workers Custom Domain. Vercel hosted it until 2026-12-05; that project is left disabled, not deleted, and
no longer deploys on push.

- **Deploy:** `scripts/deploy-site.sh` from any checkout. It builds what GitHub's `master` has in a fresh worktree
  (`pnpm build`), adds `cloudflare/_headers` (HSTS and `Access-Control-Allow-Origin: *`, as Vercel sent) and deploys
  with wrangler's own login (it unsets `CLOUDFLARE_API_TOKEN`), then checks the live site. Pushing to `master` deploys
  nothing.
- **Config:** `wrangler.jsonc`. Unknown paths answer a plain 404, as on Vercel.
- **Rollback:** `env -u CLOUDFLARE_API_TOKEN pnpm dlx wrangler@4.162.0 rollback --name mockframe-site`.
- **Cost:** none: Static Assets requests are free.
