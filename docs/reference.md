# The shopping service: reference

How it is built, what each part shows of Eider, and what building it found. Installing and running it is in the
[README](../README.md).

## Architecture

```text
                      shared/  (Eider, pure: no capabilities)
          money.ei  coupon.ei  cart.ei  validate.ei   shared.ei (ShopError)
                 |                                  |
     native (import shared.*)              shared-wasm/  (pure)
                 |                         eider build --wasm wasm.ei
                 |                                  |   + wire.ei (String in, JSON String out)
                 v                                  v
  server/  (Eider)                         web/src/wasm/shared.wasm
    store.ei   carts, orders, stock               |
               behind one sync.Lock               |
    api.ei     REST + OpenAPI (eider-openapi)     |   web/  (TypeScript)
    admin.ei   JSON-RPC admin (eider-rpc)         +-> shop.ts   typed wrapper of the module
    assets.ei  serves web/dist                         main.ts   five views, plain DOM
    app.ei     middleware (eider-http)    <-- HTTP --  api/client.ts  openapi-fetch over
    main.ei    std/config, logging, std/service                   api/schema.d.ts, generated from
                                                       `server --openapi`
```

One process serves everything: `server/target/server` answers the API under `/api`,
`/openapi.json`, `/rpc`, `/health`, `/metrics`, and the built page (`web/dist`) at `/`.

| Path | What |
|---|---|
| `GET /api/products`, `GET /api/products/{id}` | the catalog |
| `GET /api/coupons` | SAVE10 (10% off), TAKE5 ($5 off $25+), FREESHIP |
| `POST /api/carts`, `GET /api/carts/{id}` | a cart, with its totals from `shared/cart.ei` |
| `POST /api/carts/{id}/lines`, `PUT`/`DELETE /api/carts/{id}/lines/{product_id}` | add, set (0 removes), remove a line |
| `PUT`/`DELETE /api/carts/{id}/coupon` | apply or remove a coupon |
| `POST /api/carts/{id}/checkout` | checks stock, prices, takes the stock, records the order (201) |
| `GET /api/orders?email=`, `GET /api/orders/{id}` | order history |
| `GET /openapi.json` | the OpenAPI 3.1 description the routes are registered with |
| `POST /rpc` | JSON-RPC 2.0 admin API (bearer token): `admin.stats`, `admin.restock`, `admin.set_price` |
| `GET /health`, `GET /metrics` | liveness, Prometheus metrics |

The rules: quantities 1 to 10 per line, at most 20 products per cart, never more than the
stock; tax 8.25% on the subtotal after discounts; shipping $5.99, free from $50.00 after
discounts or with FREESHIP. Amounts are integer cents up to 2^53 - 1, so they are exact in
JSON and in JavaScript.

## What it shows of Eider

- **Capabilities.** `shared/` declares none, so nothing in it can touch files, the network
  or the clock, and its grant in `server/eider.toml` is empty. The WebAssembly entry is a
  package of its own (`shared-wasm/`, also pure) so the server doesn't build the wire
  format, and a dependency's grant covers every module of it. Each library is granted what its modules use
  (`eider tree`; `eider fetch` computes it and asks again when it grows); the compiler holds
  them to it on every build (E0204). In the server only `assets.ei` uses `fs`, and
  only `main.ei` (and the e2e test) use `net` and `threads` directly.
- **Value semantics and `inout`.** A cart is a `List[Item]`; `cart.add(inout items, ...)`
  changes the caller's list in place and only where the call says `inout`, and a refused
  change leaves it as it was (`shared/cart.ei`, tested in `shared/tests/cart_test.ei`).
  Records returned by the store are copies: changing one changes nothing shared.
- **Result and `?`, with `From`.** No exceptions: every rule returns
  `Result[_, shared.ShopError]`; `?` converts money errors into shop errors and shop errors
  into store errors through `From` impls (`shared/shared.ei`, `server/store.ei`). Errors have
  stable codes and messages, used by problem+json, the JSON-RPC errors and the web page.
- **No silent overflow.** Arithmetic traps on overflow in Eider, and a trap ends a service,
  so `shared/money.ei` checks before it multiplies; a hostile quantity or price is a 422,
  not a crash (tested natively and through WebAssembly).
- **`sync.Lock` and `Lock.modify`.** The store is one `Lock[Db]`; each operation is one
  critical section. Checkout checks every line's stock, prices the cart and takes the stock
  in the same section, so four shoppers racing for the last two pins get exactly two orders
  (`server/tests/e2e_test.ei`).
- **OpenAPI from the types.** Each route is registered with its operation (`server/api.ei`): that
  one value is the router pattern, the request validation (400 problem+json listing every wrong
  member, 413, 415) and the served `/openapi.json`. The handlers are plain functions over
  records: `openapi.json_body_with` reads the body into an `AddIn`, `QtyIn`, ... and writes the
  answer, `openapi.json_out` writes the answer of a route without a body, both through
  eider-json's derived codecs. The schemas are `T.json_schema()` (eider-openapi's derived `Schematic`), and the bounds are
  `@[check(...)]` on the record fields (`min`, `max`, `min_len`, `max_len`, `format = "email"`
  from `std/validate`): the derived decoder enforces them, the schema states them, and a wrong
  field is a 400 with its pointer, from the one attribute. What a type can't state stays code:
  `Money`'s range (its own schema), the path parameters, and the rules in `shared/validate.ei`
  that clean or judge a value (trimming, the domain of the address, control characters in a
  name), which answer 422 behind the 400. The TypeScript client's types are generated from the same
  document, so the page, the description and the checks can't drift apart, and the tests run
  every response through `openapi.check_response` against its operation.
- **Opt-in serialization.** Records say `@[derive(Serialize)]` (responses) or
  `@[derive(Serialize, Deserialize)]` (request bodies, admin parameters), and eider-json writes
  and reads them (`json.to_bytes`/`json.to_string`, `json.from_bytes`) through `std/serialization`:
  the API's responses, the admin API's parameters and results, the request bodies and the
  WebAssembly module's answers (`shared-wasm/wire.ei`) come from the records' fields by
  comptime reflection, and a field with no impl is a compile error with its path.
  `@[serialization(name = "price_cents")]`, `@[json(flatten)]` (an order's customer, the `ok` of a wire
  reply) and `@[serialization(skip)]` shape them; `Money` is a bare number of cents through a per-field adapter,
  `@[serialization(with = money)]` (`shared/money.ei`'s `serialize`/`deserialize`, which read through the
  range check), with its schema beside the API's in `server/api.ei`.
- **Sharing code through WebAssembly.** `eider build --wasm shared-wasm/wasm.ei` compiles the
  same modules the server imports. The page checks quantities against stock, validates the
  checkout form, looks up coupons and computes the cart's totals in the browser, and shows
  that they match the server's.
- **A service's basics from std.** `std/config` layers defaults, `SHOP_*` variables and
  `--flags` (a flag the defaults don't name is an error); `logging` (eider-logging) writes the startup and
  shutdown lines as JSON; `std/service.cancel_on_term` drains on SIGTERM/SIGINT; `main`
  returns `Result[(), String]`, so a bad setting or a port in use ends the process with
  `error: ...` and status 1 (`server/main.ei`).
- **JSON-RPC, middleware, operations.** eider-rpc's `rpc/service` for the admin API (`add_json`
  methods over records, mounted as `admin.*`); eider-http's request ids, W3C trace spans
  (`trace.wrap`, written through the service's logger), the access log through the same
  `logging` Logger (`access_log_with`), per-route metrics (`by_route`, labelled by operation
  id), problem+json for its own 404/405, CORS for the dev server, bearer auth.
- **Tests in Eider.** `test` blocks for the rules, the store, the API's encoders and the wasm
  module's answers (no `main` needed in a test file), and an end-to-end test of the whole
  service over loopback on an ephemeral port with no sleeps.

### The WebAssembly boundary today

In Eider 0.12 an `export fn` takes and returns integers, floats, `bool`, `String` (a JavaScript
`string`) and `List[u8]` (a `Uint8Array`), but not yet records or other lists. So the module
has two kinds of export (`shared-wasm/wasm.ei`):

- integer functions called directly: `line_total_cents(1299, 2)` and the shop's constants; a
  negative result is minus an error code;
- text functions, `String -> String`: `quote`, `check_customer`, `find_coupon`, `check_qty`
  and `format_cents`. The request is `<key> <value>` lines (`line 1 1299 2`, `coupon TAKE5`,
  `product 1` / `qty 3` / `stock 5`), the answer is JSON that eider-json writes from derived
  types (`Reply[T]`, `Failure`, `ErrorInfo`, `coupon.Info`, `cart.Quote`;
  `shared-wasm/wire.ei`, tested natively in `shared-wasm/tests/wire_test.ei`).

`web/src/shop.ts` wraps them in typed functions over the generated loader (`shared.js`,
`shared.d.ts`): about 90 lines, with no hand-written instantiation, input buffer or output
capture. When records can cross ([typescript_models](https://github.com/eider-lang/eider-lang/blob/main/docs/design/typescript_models.md)),
the line format and the JSON parsing go away too. Spots that can simplify as the language
grows are marked `// TODO(<repo>#<n>)` in the code.

## Gaps found in Eider

Filed while building this. Most are closed by now. Where the code still has a `TODO(<repo>#<n>)`, it does not use the fix yet.

| Issue | What | State |
|---|---|---|
| [eider-lang#136](https://github.com/eider-lang/eider-lang/issues/136) | WebAssembly exports: Strings, Lists and records across the boundary | closed (Strings and `List[u8]` in 0.4) |
| [eider-lang#137](https://github.com/eider-lang/eider-lang/issues/137) | `--wasm` modules that use core.sys's text helpers import unresolved `ec_*` functions | closed |
| [eider-lang#138](https://github.com/eider-lang/eider-lang/issues/138) | The wasm loader keeps memory private, so an `eider_write` override can't read the text | closed |
| [eider-lang#139](https://github.com/eider-lang/eider-lang/issues/139) | Host imports (`extern` in `--wasm` modules): document and type them | closed, not needed here any more |
| [eider-lang#140](https://github.com/eider-lang/eider-lang/issues/140) | `eider test` and `eider check` for a library module without `main` | closed |
| [eider-lang#143](https://github.com/eider-lang/eider-lang/issues/143) | Infer a match arm's type from its sibling arms | closed |
| [eider-lang#144](https://github.com/eider-lang/eider-lang/issues/144) | Checked integer arithmetic returning Option | closed |
| [eider-lang#145](https://github.com/eider-lang/eider-lang/issues/145) | A receiver's own method call in an argument of its `inout` call (E0301) | closed |
| [eider-lang#146](https://github.com/eider-lang/eider-lang/issues/146) | Continue a method chain on the next line | closed (not planned) |
| [eider-lang#147](https://github.com/eider-lang/eider-lang/issues/147) | `eider run --watch` | closed (`scripts/dev.sh` still polls) |
| [eider-lang#149](https://github.com/eider-lang/eider-lang/issues/149) | Explicit type arguments in calls (`json.from_json[T](x)`), inferring a generic result through `?` | closed, not needed here any more (`openapi.json_body`) |
| [eider-lang#162](https://github.com/eider-lang/eider-lang/issues/162) | Errors in a test file without `main` are reported against another file | closed |
| [eider-lang#163](https://github.com/eider-lang/eider-lang/issues/163) | `eider lint` for a library module or package without `main` | closed (`scripts/test.sh` still leaves out `shared` and the test files without a `main`; the rest is linted, clean) |
| [eider-http#7](https://github.com/eider-lang/eider-http/issues/7) | A static-file handler | closed (`server/assets.ei` is still the shop's own) |
| [eider-http#8](https://github.com/eider-lang/eider-http/issues/8) | `access_log` should write through a `std/log` Logger | closed (`access_log_with`, 0.5) |
| [eider-json#2](https://github.com/eider-lang/eider-json/issues/2) | `to_string`/`from_string`: JSON as String, not List[u8] | closed (0.5) |
| [eider-rpc#2](https://github.com/eider-lang/eider-rpc/issues/2) | Serving JSON-RPC shouldn't need a `net, io, clock` grant | open |
| [eider-openapi#3](https://github.com/eider-lang/eider-openapi/issues/3) | String accessors on `openapi.Input` | open (`query_text` and `path_text` shipped in 0.5 and are used) |

Also waited on here, and closed since: embedding the built front end in the binary (eider-lang#160; see CHANGELOG), `let ... else` (#106),
List literals (#49), `if` as an argument (#48), computed `assert`/`panic` messages (#47), grants per imported module (#60), and
attributes for the schema bounds a type can't state (eider-lang#101).

Eider 0.5 brought derived schemas and typed handlers (eider-openapi#1), `json.to_string`, `access_log_with`, tracing and per-route metrics, `http/testing`, `check_response` and `rpc/service`; Eider 0.4 brought what the example
waited for: automatic JSON derive (#99), Strings across the WebAssembly boundary, core.sys
in `--wasm` (#137), `std/log`, `std/config` and `std/service` (#24), `main` returning
`Result` (#12), records spanning lines without commas (#76) and floats (#43; money stays
integer cents). `Trait.m(x)`, associated types and `dyn Trait` are not used: nothing here
needed them.
