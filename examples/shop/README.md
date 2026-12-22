# Shop: a larger project in areas

Products and orders over HTTP, laid out the way a project that has grown past one file should be. Port 8180.

```
shop/
  shop.neno            the program: serve line, use lines, tables, and the routes grouped by area (products, orders)
  plugins/             our own plugins, one file each, flat: plugins/NAME.neno
    money.neno           money in whole cents (cents of "12.50", a text from cents)
    pricing.neno         what an order costs; it uses the money plugin (a plugin may use a plugin)
    checks.neno          what a request may hold; gives back "" or the sentence for the 422 answer
  money.test.neno      one test file for each plugin, beside the plugins/ folder (this is where a test finds them)
  pricing.test.neno
  checks.test.neno
  smoke.sh             the route check: builds, starts the program for 20 seconds, calls every route with curl
  public/index.html    served with `serve the files in "public"`
```

Why it is cut this way, with today's Neno:

- A plugin file holds only `define` blocks, `when the program starts`, `use` lines and top-level `remember` and `make a buffer`
  lines. Tables, `serve` and `when someone ...` routes stay in `shop.neno`. So the routes stay short and the logic that has
  no request in it goes into plugin phrases that a test can call.
- A plugin name is lower case letters, digits and `_`. Folders in a plugin name (`use the auth/tokens plugin`) do not work yet.
- Give every phrase of a plugin the plugin's name as a prefix (`money.cents`). Two plugins that define the same phrase are not
  reported: the later one silently wins.

Run it from a folder that has no `plugins/` folder of its own (the parent of `shop/`, or the repository root with `--plugins plugins`):

    neno test shop                          every `*.test.neno` in the folder: 18 checks
    sh shop/smoke.sh                        the 11 route checks (NENO names the neno program)
    neno run --time 60 shop/shop.neno       then open http://localhost:8180/

From the repository root: `neno test examples/shop --plugins plugins`.
