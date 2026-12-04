#!/usr/bin/env python3
"""AGENTS.md rule 1 for the Chrome extension: each entry breaks one rule in
Extension/src, runs `bun test`, and reports which tests failed. "SURVIVED" means no
test noticed. Sources are always restored.

  python3 -I scripts/mutation-check-extension.py .
"""
import pathlib, re, subprocess, sys

repo = pathlib.Path(sys.argv[1])
E = "Extension/src/"
M = [
 ("E1 token to impostor", E+"gateway.ts", "if (hello.proof !== undefined && hello.proof === (await hmac(pairing.secret, nonce))) return port;", "if (hello.proof !== undefined) return port;"),
 ("E2 proof ignored", E+"gateway.ts", "if (hello.proof !== undefined && hello.proof === (await hmac(pairing.secret, nonce))) return port;", "return port;"),
 ("E3 revoked as unreachable", E+"gateway.ts", "if (unknownToClew) throw new GatewayError(\"revoked\"", "if (false) throw new GatewayError(\"revoked\""),
 ("E4 last port not first", E+"gateway.ts", "const order = pairing ? [pairing.port, ...PORTS.filter((p) => p !== pairing.port)] : [...PORTS];", "const order = [...PORTS];"),
 ("E5 hmac over nonce+x", E+"gateway.ts", "new TextEncoder().encode(message)", "new TextEncoder().encode(message + \"x\")"),
 ("E6 401 not revoked", E+"gateway.ts", "if (r.status === 401) throw new GatewayError(\"revoked\"", "if (r.status === 999) throw new GatewayError(\"revoked\""),
 ("E7 any playlist", E+"youtube.ts", "u.searchParams.get(\"list\") === \"WL\"", "u.searchParams.has(\"list\")"),
 ("E8 any host", E+"youtube.ts", "u.hostname === \"www.youtube.com\" && ", ""),
 ("E9 lax id", E+"youtube.ts", "const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;", "const VIDEO_ID = /^[A-Za-z0-9_%-]{10,11}$/;"),
 ("E10 no-videos unread", E+"youtube.ts", "  if (/^no videos?$/i.test(t)) return 0;\n", ""),
 ("E11 views as count", E+"youtube.ts", "/^([\\d,.\\u00a0 ]+) videos?$/i", "/^([\\d,.\\u00a0 ]+) \\w+$/i"),
 ("E12 thousands kept", E+"youtube.ts", "m[1].replace(/[,.\\u00a0 ]/g, \"\")", "m[1].split(\",\")[0]!"),
 ("E13 found = parsed", E+"youtube.ts", "scan: { found: rows.length, parsed:", "scan: { found: entries.length, parsed:"),
 ("E14 total guessed", E+"youtube.ts", "...(total === undefined ? {} : { listTotal: total }),", "listTotal: total ?? entries.length,"),
 ("E15 title attr only", E+"youtube.ts", "(link?.getAttribute(\"title\") || link?.textContent || \"\")", "(link?.getAttribute(\"title\") || \"\")"),
 ("E17 redirects followed", E+"gateway.ts", "{ redirect: \"error\" }", "{ redirect: \"follow\" }"),
 ("E18 progress selector", E+"youtube.ts", "\"ytw-thumbnail-overlay-resume-playback-renderer .ytwThumbnailOverlayResumePlaybackRendererThumbnailOverlayResumePlaybackProgress\"", "\"ytw-thumbnail-overlay-resume-playback-renderer .renamed\""),
 ("E19 progress range", E+"youtube.ts", "pct >= 0 && pct <= 100 ?", "true ?"),
 ("E20 progress as percent", E+"youtube.ts", "Math.round(pct) / 100", "pct"),
 ("E21 progress dropped", E+"youtube.ts", "entries.push(progress === undefined ? { externalRef: id, title } : { externalRef: id, title, progress });", "entries.push({ externalRef: id, title });"),
 ("E22 turned off looks failed", E+"gateway.ts", "    if (r.status === 409) throw new GatewayError(\"turnedOff\", \"list turned off in Clew\", 409);\n", ""),
 ("E23 always at top", E+"x.ts", "atTop: cells.length > 0 && cells[0]?.top === 0", "atTop: true"),
 ("E24 rows unsorted", E+"x.ts", "    .sort((a, b) => (a.top ?? Infinity) - (b.top ?? Infinity));\n", "    ;\n"),
 ("E25 quoted text", E+"x.ts", ".find((t) => !inQuote(post, t))", ".find(() => true)"),
 ("E26 quoted id", E+"x.ts", "if (!link || inQuote(post, link)) continue;", "if (!link) continue;"),
 ("E27 jump unseen", E+"x.ts", "} else if (this.state === \"running\" && !readable.some((p) => this.refs.has(p.externalRef))) {", "} else if (false) {"),
 ("E28 run from anywhere", E+"x.ts", "this.state = window.atTop ? \"running\" : \"broken\";", "this.state = \"running\";"),
 ("E29 unreadable hidden", E+"x.ts", "found: parsed + this.unreadable,", "found: parsed,"),
 ("E30 click inverted", E+"x.ts", "const bookmarked = button.matches(SELECTORS.bookmark);", "const bookmarked = !button.matches(SELECTORS.bookmark);"),
 ("E31 wrong endpoint", E+"gateway.ts", "this.post(pairing, \"/v1/bookmark\", request)", "this.post(pairing, \"/v1/import\", request)"),
 ("E32 bookmark answer lax", E+"contract.ts", "return isObject(v) && isInt(v.listCount) && isImportResult(v.result);", "return isObject(v);"),
 ("E33 zero id", E+"x.ts", "return id && !id.startsWith(\"0\") ? id : undefined;", "return id;"),
 ("E34 article title ignored", E+"x.ts", "const title = articleTitle(post) || postText(post) ||", "const title = postText(post) ||"),
 ("E35 history page missed", E+"x.ts", "(u.pathname === \"/i/history\" || u.pathname === \"/i/bookmarks\")", "u.pathname === \"/i/bookmarks\""),
 ("E36 quoted article", E+"x.ts", "if (!cover || inQuote(post, cover)) return undefined;", "if (!cover) return undefined;"),
 ("E37 author as title", E+"x.ts", "(d) => !d.closest(SELECTORS.userName) && (d.textContent ?? \"\").trim() !== \"\",", "(d) => (d.textContent ?? \"\").trim() !== \"\","),
 ("E38 forget does nothing", E+"x.ts", "    this.entries.splice(i, 1);\n", "    if (i < -1) this.entries.splice(i, 1);\n"),
 ("E39 run not shortened", E+"x.ts", "    if (i < this.run) this.run -= 1;\n", ""),
 ("E40 unbookmarked rows kept", E+"x.ts", "if (post && !isUnbookmarked(post)) posts.push", "if (post) posts.push"),
 ("E41 forgotten stays forgotten", E+"x.ts", "    this.refs.delete(ref);\n", ""),
 ("E42 click forgets nothing", E+"x.ts", "  if (!click.bookmarked) scan?.forget(click.entry.externalRef);", "  void scan; void click;"),
 # The end of the list (SPEC 2026-11-13)
 ("E43 loading ignored", E+"x.ts", "  if (root.querySelector(SELECTORS.loading)) return undefined;\n", ""),
 ("E44 Retry row is the end", E+"x.ts", "if (last.querySelector(SELECTORS.post) || last.querySelector(SELECTORS.control)) return undefined;", "if (last.querySelector(SELECTORS.post)) return undefined;"),
 ("E45 text row is the end", E+"x.ts", "  if ((last.textContent ?? \"\").trim() !== \"\") return undefined;\n", ""),
 ("E46 rows above unchecked", E+"x.ts", "    if (!post) return undefined;\n    if (!isUnbookmarked(post) && readPost(post, postBy) === undefined) return undefined;\n", ""),
 ("E47 last in DOM order", E+"x.ts", "  const last = cells[cells.length - 1];", "  const last = Array.from(root.querySelectorAll(SELECTORS.cell)).pop();"),
 ("E48 end with no posts", E+"x.ts", "if (cells.length < 2 || !last) return undefined;", "if (!last) return undefined;"),
 ("E49 whole despite unreadable", E+"x.ts", "return this.unreadable === 0 && this.entries.length > 0 &&", "return this.entries.length > 0 &&"),
 ("E50 whole despite a break", E+"x.ts", "this.entries.length > 0 && this.run === this.entries.length;", "this.entries.length > 0;"),
 ("E51 end sent when not whole", E+"x.ts", "...(reachedEnd && this.whole ? { reachedEnd: true } : {}),", "...(reachedEnd ? { reachedEnd: true } : {}),"),
 ("E52 end always sent", E+"x.ts", "...(reachedEnd && this.whole ? { reachedEnd: true } : {}),", "reachedEnd: true,"),
 ("E53 no load time", E+"x.ts", "      pageLoadedAt: this.loadedAt,\n", ""),
 ("E54 load time is the send time", E+"x.ts", "      pageLoadedAt: this.loadedAt,\n", "      pageLoadedAt: Date.now(),\n"),
 # List switches reach the extension (SPEC "Collections", 2026-12-02)
 ("E55 off list still on", E+"lists.ts", "return !(Array.isArray(stored) && stored.includes(source));", "return true;"),
 ("E56 on lists stored as off", E+"lists.ts", ".filter((l) => !l.on)", ".filter((l) => l.on)"),
 ("E57 off added twice", E+"lists.ts", "return off.includes(source) ? off : [...off, source];", "return [...off, source];"),
 ("E58 gate open before storage", E+"lists.ts", "  on = false;\n", "  on = true;\n"),
 ("E59 gate calls without a flip", E+"lists.ts", "    if (flipped) this.changed(on);", "    this.changed(on);"),
 ("E60 gate ignores changes", E+"lists.ts", "      heard = true;\n      this.set(stored);\n", "      heard = true;\n"),
 ("E61 lists posted", E+"gateway.ts", "? { method: \"GET\", headers: auth }", "? { method: \"POST\", headers: auth, body: \"{}\" }"),
 ("E62 lists answer lax", E+"contract.ts", "v.lists.every((l) => isObject(l) && typeof l.source === \"string\" && typeof l.on === \"boolean\")", "v.lists.every((l) => isObject(l))"),
 ("E63 stale read wins", E+"lists.ts", "      (stored) => heard || this.set(stored),", "      (stored) => this.set(stored),"),
 ("E64 failed read stays shut", E+"lists.ts", "      () => heard || this.set(undefined),", "      () => {},"),
 ("E65 any list is Watch Later", E+"lists.ts", "[source];\n}", "[source] ?? \"listWatchLater\";\n}"),
 ("E66 unpair ignored", E+"lists.ts", "  if (still?.clientId !== pairing.clientId || still.token !== pairing.token) return;\n", ""),
 ("E67 new token ignored", E+"lists.ts", "still?.clientId !== pairing.clientId || still.token !== pairing.token", "still?.clientId !== pairing.clientId"),
 ("E68 unreachable clears", E+"lists.ts", "  } catch {\n    return;\n  }", "  } catch {\n    return deps.store([]);\n  }"),
 ("E69 moved page trusted", E+"articles.ts", "const loadedHere = facts?.loadedAt === undefined || withoutPlace(facts.loadedAt) === withoutPlace(info.url);", "const loadedHere = true;"),
 ("E70 a #place is a move", E+"articles.ts", "withoutPlace(facts.loadedAt) === withoutPlace(info.url)", "facts.loadedAt === info.url"),
 ("E71 og:title ignored", E+"articles.ts", "(pdf ? fileName(info.url) : trusted?.ogTitle?.trim())", "(pdf ? fileName(info.url) : undefined)"),
 ("E72 PDF by its title", E+"articles.ts", "(pdf ? fileName(info.url) : trusted?.ogTitle?.trim())", "trusted?.ogTitle?.trim()"),
 ("E73 PDF canonical", E+"articles.ts", "const canonical = pdf ? undefined : trusted?.canonical || undefined;", "const canonical = trusted?.canonical || undefined;"),
 ("E74 any scheme saveable", E+"articles.ts", "/^https?:\\/\\//i.test(url)", "/^[a-z]+:/i.test(url)"),
 ("E75 already says saved", E+"articles.ts", "already: \"alreadyInClew\"", "already: \"savedToClew\""),
 ("E76 off said twice", E+"articles.ts", "  if (answer.problem === \"turnedOff\") return \"\";\n", ""),
 ("E77 PDF name encoded", E+"articles.ts", "    return decodeURIComponent(last);", "    return last;"),
 ("E78 article answer lax", E+"contract.ts", "[\"added\", \"already\", \"alreadyRead\", \"restored\"].includes(v.saved as string)", "typeof v.saved === \"string\""),
 ("E79 articles unnamed", E+"lists.ts", ", \"extension.articles\": \"listArticles\" }", " }"),
 ("E80 saved while off", E+"articles.ts", "  if (listsOff?.includes(\"extension.articles\")) return Promise.resolve({ ok: false, problem: \"turnedOff\" });\n", ""),
 ("E16 checks lax", E+"contract.ts", "[\"added\", \"renamed\", \"restored\", \"letGo\", \"skipped\", \"progressed\"].every((k) => isInt(r[k]))", "true"),
 ("E81 raw address as title", E+"articles.ts", "info.tabTitle.trim() || \"\";", "info.tabTitle.trim() || info.url;"),
 ("E82 tracking names by case", E+"address.ts", "const n = name.toLowerCase();", "const n = name;"),
 ("E83 trailing slash kept", E+"address.ts", ".replace(/\\/+$/, \"\")", ""),
 ("E84 www kept", E+"address.ts", "const site = host.startsWith(\"www.\") ? host.slice(4) : host;", "const site = host;"),
 ("E85 300 words a minute", E+"reading.ts", "const WORDS_A_MINUTE = 600;", "const WORDS_A_MINUTE = 300;"),
 ("E87 counted in the back", E+"reading.ts", "if (!inFront || dtMs <= 0", "if (dtMs <= 0"),
 ("E88 any unread part", E+"reading.ts", "!this.read.has(index) && onScreen(view, windowHeight)", "!this.read.has(index)"),
 ("E89 a third shown is on screen", E+"reading.ts", "view.shown >= 0.5 * Math.min", "view.shown >= 0.3 * Math.min"),
 ("E90 missed ticks count", E+"reading.ts", "Math.min(dtMs, MAX_TICK_MS)", "dtMs"),
 ("E91 tall part by time only", E+"reading.ts", "const share = Math.min(seen, spent / need);", "const share = spent / need;"),
 ("E92 later round merged", E+"reading.ts", "if (!kept || next.round > kept.round) return", "if (!kept) return"),
 ("E93 earlier rounds kept", E+"reading.ts", "rounds.get(ref) === r.round", "rounds.has(ref)"),
 ("E95 read articles counted", E+"reading.ts", "saved.find((a) => !a.read && ", "saved.find((a) => "),
 ("E97 article with its page", E+"page-text.ts", "bestText < 0.85 * text", "bestText < 0.5 * text"),
 ("E98 nested parts twice", E+"page-text.ts", "      if (up.matches(PARTS)) return false;\n", ""),
 ("E86 unspaced at 600 a minute", E+"reading.ts", "characters / CHARACTERS_A_MINUTE", "characters / WORDS_A_MINUTE"),
 ("E96 own sites tracked", E+"reading.ts", "return !!host && !isOwnSite(host);", "return !!host;"),
 ("E99 many sites tracked", E+"reading.ts", "/^\\*:\\/\\/([^/*]+)\\/\\*$/", "/^\\*:\\/\\/([^/]+)\\/\\*$/"),
 ("E101 earlier sitting's time lost", E+"reading.ts", "this.spent.get(i) ?? before * need", "this.spent.get(i) ?? 0"),
 ("E102 two tabs not added up", E+"reading.ts", "Math.max(kept.fraction, next.fraction, shareRead(weights, state))", "Math.max(kept.fraction, next.fraction)"),
 ("E103 partly share shrinks", E+"reading.ts", "partly[i] = Math.max(partly[i] ?? 0, share)", "partly[i] = share"),
 ("E104 fitted part stays partly", E+"reading.ts", "      this.partly.delete(i);\n      return true;\n    }\n    // Taller", "      return true;\n    }\n    // Taller"),
 ("E105 path not encoded as Clew", E+"address.ts", "const path = encodeAsClew(url.pathname", "const path = (url.pathname"),
 ("E106 query not encoded as Clew", E+"address.ts", "?${encodeAsClew(kept.join(\"&\"))}", "?${kept.join(\"&\")}"),
 ("E107 any length", E+"address.ts", "  if (new TextEncoder().encode(address).length > MAX_ADDRESS) return undefined;\n", ""),
 ("E108 any round", E+"contract.ts", "Number.isInteger(a.round)", "typeof a.round === \"number\""),
 ("E94 0.29 is 28 points", E+"reading.ts", "Math.floor(share * 100 + 1e-6)", "Math.floor(share * 100)"),
 ("E100 tall part from anywhere", E+"reading.ts", "    const seen = Math.max(seenBefore, Math.min(1, view.reach / view.height));", "    const seen = Math.min(1, view.reach / view.height);"),
 ("E109 punctuation is a word", E+"reading.ts", ".filter((w) => /[\\p{L}\\p{N}]/u.test(w))", ".filter((w) => w !== \"\")"),
 ("E110 time banked at a tall part's bottom", E+"reading.ts", "    if (tall && view.from > seenBefore * view.height + 1) return false;\n", ""),
 ("E111 a shorter tab's parts", E+"reading.ts", "next.weights.length >= kept.weights.length ? next.weights : kept.weights", "next.weights.length ? next.weights : kept.weights"),
 ("E112 what the page said dropped", E+"reading.ts", "Math.max(kept.fraction, next.fraction, shareRead", "Math.max(kept.fraction, shareRead"),
 ("E113 own subdomains tracked", E+"reading.ts", "host === own || host.endsWith(`.${own}`)", "host === own"),
 ("E114 own site on a port", E+"reading.ts", ".replace(/:\\d+$/, \"\")", ""),
 ("E115 backslash not as Clew", E+"address.ts", "/[[\\]{}|^`\\\\]/g", "/[[\\]{}|^`]/g"),
 ("E116 stray percent not as Clew", E+"address.ts", "    .replace(/%(?![0-9A-Fa-f]{2})/g, \"%25\");", "    ;"),
 ("E117 place at the first part on screen", E+"resume.ts", "boxes.findIndex((b) => b.top + b.height > 0)", "boxes.findIndex((b) => b.top > 0)"),
 ("E118 past the text is nowhere", E+"resume.ts", "  if (part < 0) return { part: boxes.length - 1, into: 1 };\n", "  if (part < 0) return undefined;\n"),
 ("E119 into ignored", E+"resume.ts", "const y = scrollY + box.top + place.into * box.height;", "const y = scrollY + box.top;"),
 ("E120 scrolled past the end", E+"resume.ts", "Math.min(maxScroll, Math.round(y))", "Math.round(y)"),
 ("E121 resume before the part is there", E+"resume.ts", "  if (!box) return undefined;\n", "  if (!box) return Math.max(0, maxScroll);\n"),
 ("E122 resume past a #place", E+"resume.ts", "hash.length > 1 || ", ""),
 ("E123 resume over Chrome's own place", E+"resume.ts", " || scrollY > NEAR) return false;", ") return false;"),
 ("E124 resume to the start", E+"resume.ts", "  return place.part > 0 || place.into > 0;\n", "  return true;\n"),
 ("E125 every little move kept", E+"resume.ts", "Math.abs(kept.into - now.into) >= 0.05", "kept.into !== now.into"),
 ("E126 any place from a page", E+"resume.ts", "into >= 0 && into <= 1;", "true;"),
 ("E127 the older place kept", E+"reading.ts", "const place = next.place ?? kept.place;", "const place = kept.place ?? next.place;"),
 ("E128 place dropped when the page says none", E+"reading.ts", "const place = next.place ?? kept.place;", "const place = next.place;"),
]
results = []
for name, path, old, new in M:
    f = repo / path
    orig = f.read_text()
    if orig.count(old) != 1:
        results.append((name, f"PATTERN NOT UNIQUE ({orig.count(old)})", [])); continue
    try:
        f.write_text(orig.replace(old, new))
        p = subprocess.run(["bun", "test"], cwd=repo / "Extension", capture_output=True, text=True, timeout=300)
        out = p.stdout + p.stderr
        failed = sorted(set(re.findall(r"\(fail\) (.+?)(?: \[|$)", out, re.M)))
        results.append((name, "KILLED" if failed else "SURVIVED", failed))
    finally:
        f.write_text(orig)
for name, verdict, failed in results:
    print(f"{name:26} {verdict:10} {'; '.join(failed)}")
