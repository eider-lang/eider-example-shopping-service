# The shopping service: development

Building, running with rebuilds, and testing. The short version is in the [README](../README.md), the architecture in
[reference.md](reference.md).

## Running it

Requirements: `eider` with the 0.11 toolchain (from eider-lang's latest release:
`sh install.sh --toolchain`), clang 17+ with the wasm32 target and `wasm-ld`, and Node 20.19+.

```sh
sh scripts/build.sh          # fetch, shared -> wasm, server, client generation, web/dist
cd server && ./target/server # http://127.0.0.1:8080 (--port=N or SHOP_PORT changes it)
```

Settings are `--port`, `--admin.token`, `--web.dir` and `--cors.origin`, or `SHOP_PORT`,
`SHOP_ADMIN_TOKEN`, `SHOP_WEB_DIR` and `SHOP_CORS_ORIGIN` (flags win). Without an admin token a
random one is logged at startup:

```sh
curl -s localhost:8080/rpc -H "Authorization: Bearer $SHOP_ADMIN_TOKEN" \
     -H 'Content-Type: application/json' \
     -d '{"jsonrpc":"2.0","method":"admin.restock","params":{"product_id":6,"qty":5},"id":1}'
```

Development, with both sides rebuilding on change:

```sh
sh scripts/dev.sh            # Vite on http://localhost:5173, the server on :8181 (PORT=... moves it)
```

A change to a `.ei` file in `server/`, `shared/` or `shared-wasm/` rebuilds and restarts the server (and
rebuilds the wasm module and the generated client); Vite reloads the page. The page calls
the server directly, which allows the dev origin with CORS.

## Tests

```sh
sh scripts/test.sh           # build, then everything below
```

| What | Where | Runs with |
|---|---|---|
| lints: `[lints] all = "deny"` in each `eider.toml` | `server` (all modules, via `main.ei`; the e2e test), `shared-wasm` | `eider lint` |
| money, cart, coupons, validation | `shared/tests/*_test.ei` | `eider test` |
| the wasm module's requests and answers | `shared-wasm/tests/*_test.ei` | `eider test` |
| the store (carts, checkout atomicity, admin); the API in process (`http/testing`, every response checked against its operation), errors, encoders, static paths | `server/tests/{store,api}_test.ei` | `eider test` |
| the whole service over loopback: 50 checks | `server/tests/e2e_test.ei` | `eider run` |
| the wasm module from TypeScript, the client | `web/src/**/*.test.ts` | vitest |
| a purchase in a browser | `web/e2e/purchase.spec.ts` | Playwright (Chromium) |

### End-to-end test in a browser

The Playwright test starts `server/target/server` on port 4173 serving `web/dist`, then
browses, adds to the cart (the wasm module refuses more than the stock), checks the totals
and that the browser's agree with the server's, applies a coupon, checks out through
validation, and checks the confirmation, the history and the stock.

It needs Chromium for Playwright 1.63 (`cd web && npx playwright install chromium`) and its
system libraries (`npx playwright install-deps chromium`, which needs root). Where the
browser is missing or can't start, the test is skipped and says why. On a host where the
libraries can't be installed system-wide (Fedora Atomic, for example), unpack them
somewhere and point `LD_LIBRARY_PATH` at them:

```sh
mkdir -p ~/chromium-libs && cd ~/chromium-libs
dnf download --arch x86_64 atk at-spi2-atk at-spi2-core libXcomposite libXdamage libXfixes \
    libXrandr libXi libXtst libxkbcommon libxshmfence mesa-libgbm alsa-lib
for r in *.rpm; do rpm2cpio "$r" | cpio -idm; done
LD_LIBRARY_PATH=~/chromium-libs/usr/lib64 sh scripts/test.sh
```

## Layout

```text
shared/      the shop's rules (Eider package `shared`), pure
shared-wasm/ the WebAssembly module (package `shared_wasm`): wasm.ei, the exports; wire.ei, requests and answers
server/      the service (Eider package `server`), tests/: unit and end-to-end tests
web/         the front end: src/main.ts, src/shop.ts, src/api/ (generated types + client),
             scripts/gen-api.mjs, e2e/ (Playwright)
scripts/     build.sh, test.sh, dev.sh, env.sh (finds the toolchain)
```

Generated files (`web/src/wasm/`, `web/src/api/schema.d.ts`, `web/dist/`,
`server/target/`) are not committed; `scripts/build.sh` makes them.
