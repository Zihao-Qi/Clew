# Gateway contract, `/v1`

These JSON files are the contract between Clew's Gateway (Swift) and its clients
(the Chrome extension in `Extension/`). Both sides test against them: the Swift
tests decode each file into the Gateway's types and re-encode it unchanged; the
extension's tests type-check and parse the same files. Change a file here and both
test suites must pass again.

| File | Endpoint |
|---|---|
| `hello.response.json` | `GET /v1/hello?nonce=…&client=…` (`proof` only for a known client) |
| `pair.request.json`, `pair.response.json` | `POST /v1/pair` |
| `import.request.json`, `import.response.json` | `POST /v1/import`, `Authorization: Bearer <token>` (YouTube: `listTotal`) |
| `import-x.request.json`, `import-x.response.json` | `POST /v1/import` for X bookmarks: no `listTotal`; `fromTop` is the unbroken run from the top; `pageLoadedAt` (ms since 1970, optional) when the page loaded |
| `bookmark.request.json`, `bookmark.response.json` | `POST /v1/bookmark`, `Authorization: Bearer <token>`: the bookmark button was clicked (`bookmarked` false = removed) |
| `lists.response.json` | `GET /v1/lists`, `Authorization: Bearer <token>`: each list and whether it is on in Clew's Settings (the extension stops for a list that is off) |
| `articles.request.json`, `articles.response.json` | `POST /v1/articles`, `Authorization: Bearer <token>`: a page saved to Articles; `canonical` optional (only when the page's own, not after its address changed in place); `saved` is `added`, `already`, `alreadyRead` or `restored`. Clew applies the address rules itself |
| `failure.response.json` | any error: `{"error": "…"}` with a 4xx/5xx status |

Every request must carry `Host: 127.0.0.1:<port>`; an `Origin`, if present, must be
the extension's. Clew listens on the first free port of 39271–39275.
