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
| `articles.list.response.json` | `GET /v1/articles`, `Authorization: Bearer <token>`: the saved articles (not deleted), so Chrome matches pages itself; `keys` are every address key that is the article (its `ref` first); `round` grows with "Not read" and with saving it again after a delete. 409 when Articles is off |
| `article-keys.json` | Not a message: addresses and the key each is matched by (`null`: not saveable). Clew (`Articles.swift`) and the extension (`src/address.ts`) both check every row, so a page in Chrome is matched as Clew matches it |
| `articles.progress.request.json`, `articles.progress.response.json` | `POST /v1/articles/progress`, `Authorization: Bearer <token>`: the share of an article read in Chrome (0–1) in reading `round`; `result` is `counted`, `read` (90% or more: a tick dated today, or read already), `stale` (an earlier round) or `gone` (not saved). 400 for a share outside 0–1, 409 when Articles is off |
| `failure.response.json` | any error: `{"error": "…"}` with a 4xx/5xx status |

Every request must carry `Host: 127.0.0.1:<port>`; an `Origin`, if present, must be
the extension's. Clew listens on the first free port of 39271–39275.
