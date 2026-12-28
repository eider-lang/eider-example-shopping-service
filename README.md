# eider-example-shopping-service

**The Eider Shop: a small but complete web shop that shows how to build a service with
[Eider](https://github.com/eider-lang/eider-lang), for people who want to read a real program.**

[Run it](#get-started) · [Architecture](docs/reference.md#architecture) · [What it shows of Eider](docs/reference.md#what-it-shows-of-eider) · [Development](docs/development.md)

> [!WARNING]
> **Alpha, and an example.** It changes with Eider's minor versions. It is meant to be read, not to sell things: there is no payment, carts
> and orders live in memory and are gone when the server stops, and customers don't sign in, so anyone can ask for an order by its number
> or its email address.

It has a catalog, carts, coupons, checkout and order history. The backend is all Eider, and the front end is a thin layer of TypeScript.

- **One set of rules.** Prices, discounts, tax and input checks are one Eider package. The server compiles it natively and the page loads
  it as WebAssembly, so both compute the same totals and refuse the same input with the same messages.
- **One description of the API.** The routes, the request checks, `/openapi.json` and the TypeScript client all come from the same types.
- **Rules that can't reach out.** The shared package declares no capabilities, so nothing in it can touch files, the network or the clock.
- **Safe under load.** A checkout checks and takes the stock in one step. Four shoppers racing for the last two pins get exactly two orders.
- **A service's daily needs.** Settings, JSON logs, metrics, tracing, an admin API and a clean stop on SIGTERM.
- **Tested end to end.** Unit tests, 50 checks over a real socket, and a purchase in a browser.

## Get started

You need [Eider](https://github.com/eider-lang/eider-lang#get-started) 0.11, clang 17 or newer with the wasm32 target, `wasm-ld`, and
Node 20.19 or newer.

```sh
git clone https://github.com/eider-lang/eider-example-shopping-service.git
cd eider-example-shopping-service
sh scripts/build.sh              # the WebAssembly module, the server, the client and the page
cd server && ./target/server     # http://127.0.0.1:8080
```

Open the address in a browser for the shop. `--port=N` or `SHOP_PORT` changes the port. The other settings, and a mode that rebuilds on
every change, are in [docs/development.md](docs/development.md#running-it).

## Examples

### Use the API

Make a cart, put two mugs in it and apply a coupon:

```sh
curl -s -X POST localhost:8080/api/carts
curl -s localhost:8080/api/carts/1/lines -H 'Content-Type: application/json' -d '{"product_id":1,"qty":2}'
curl -s -X PUT localhost:8080/api/carts/1/coupon -H 'Content-Type: application/json' -d '{"code":"SAVE10"}'
```

The last answer, with line breaks added:

```json
{"id":1,
 "lines":[{"product_id":1,"name":"Eider mug","unit_cents":1299,"qty":2,"line_total_cents":2598,"stock":25}],
 "coupon":"SAVE10",
 "quote":{"subtotal_cents":2598,"discount_cents":260,"shipping_cents":599,"tax_cents":193,"total_cents":3130,"coupon_applied":true}}
```

Asking for nine hoodies when there are five is a 409, with a message made for people:

```sh
curl -s localhost:8080/api/carts/1/lines -H 'Content-Type: application/json' -d '{"product_id":4,"qty":9}'
```

```json
{"type":"about:blank","title":"Conflict","status":409,"detail":"only 5 of product 4 in stock (wanted 9)","errors":[{"in":"body","pointer":"#/qty","detail":"only 5 of product 4 in stock (wanted 9)"}]}
```

### A rule that both sides run

From [`shared/cart.ei`](shared/cart.ei). The `?` passes an error on, and `money.add` refuses a sum that is out of range:

```rust
/// The sum of the lines, checked.
pub fn subtotal(lines: List[Line]) -> Result[money.Money, shared.ShopError] {
    let mut s = money.zero()
    for l in lines {
        s = money.add(s, line_total(l)?)?
    }
    Ok(s)
}
```

## What is where

| Directory | Contents |
|---|---|
| [`shared/`](shared/) | the shop's rules: money, carts, coupons, checks |
| [`shared-wasm/`](shared-wasm/) | the same rules as a WebAssembly module |
| [`server/`](server/) | the service: the store, the API, the admin API, the files of the page |
| [`web/`](web/) | the page, in TypeScript |

It uses [eider-http](https://github.com/eider-lang/eider-http), [eider-openapi](https://github.com/eider-lang/eider-openapi),
[eider-rpc](https://github.com/eider-lang/eider-rpc), [eider-json](https://github.com/eider-lang/eider-json) and
[eider-logging](https://github.com/eider-lang/eider-logging), all at 0.11.0. The routes, the rules in numbers and the design are in
[docs/reference.md](docs/reference.md).

## Limits

- **The WebAssembly boundary is narrow.** Records and most lists can't cross it, so the page passes text in and gets JSON back:
  [the details](docs/reference.md#the-webassembly-boundary-today).
- **Some code is older than the language.** Places marked `TODO` wait for a feature that Eider has by now:
  [the list](docs/reference.md#gaps-found-in-eider).

## Development

```sh
sh scripts/test.sh                        # build, then every test
SKIP_E2E_BROWSER=1 sh scripts/test.sh     # without the browser test, which needs Playwright's Chromium
```

What each test covers, the browser test and the layout are in [docs/development.md](docs/development.md). `VERSION` holds this example's
version; [CHANGELOG.md](CHANGELOG.md) lists the changes.

## License

Copyright 2026 klxdev. Licensed under the [Apache License, Version 2.0](LICENSE).
