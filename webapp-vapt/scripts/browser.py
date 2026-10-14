#!/usr/bin/env python3
"""
Scope-enforcing headless-browser harness — the dynamic client-side leg the HTTP
tools cannot cover.

capture.py sees the wire; it never runs the page. A DOM-based XSS, a clickjacking
frame, a client-side redirect, an SPA route that only exists after the bundle
executes — none of these are visible to a request/response transcript. This harness
loads the page in a real browser (headless Chromium via Playwright), runs its
JavaScript, and records what the browser actually *did* — because in this skill the
proof of a client-side bug is execution in a browser, not reflection in a response.

It obeys the same two rules as the rest of the toolchain:
  1. SCOPE. Every navigation is checked against scope.allow (same loader as
     capture.py). An out-of-scope host is refused with exit code 3. Do not work
     around it; widen scope only with authorization.
  2. EVIDENCE. Every action writes a self-contained artifact into evidence/ that a
     finding's evidence_file can point at — a screenshot, the post-JS DOM, and a
     JSON record of what executed.

And it keeps the skill's proof discipline:
  - A payload *reflecting* is not a finding. A payload *executing* is the proof.
    The domxss action distinguishes the two and reports EXECUTED / REFLECTED-ONLY /
    NOT-REFLECTED explicitly.
  - The default XSS payload is a BENIGN marker call (window.__vapt_xss__(...)), never
    a destructive action. You are proving execution, not causing damage.
  - --clean runs with no stored session (fresh browser context, jar ignored). That is
    the mode the vapt-verifier agent uses to reproduce a finding from a genuinely fresh
    session — automation that still passes through the verification gate is what puts
    this ahead of a scanner that auto-validates and trusts itself.

Dependency (install once, per machine):
    python -m pip install playwright
    python -m playwright install chromium

Actions
-------
  shot     navigate + full-page screenshot + post-JS DOM. Visual evidence for a
           rendered XSS, a defacement, a UI-level logic state.

  render   navigate, then dump the runtime-discovered surface: every link, form,
           and fetch/XHR endpoint the bundle actually called. This is how SPA routes
           that exist only after the JS runs get enumerated (see methodology Phase 03).

  domxss   load an injection point in the browser with instrumentation installed
           BEFORE any page script runs (alert/confirm/prompt hooks, a marker sink,
           console + pageerror + dialog capture), then report whether the payload
           EXECUTED. This is the check capture.py structurally cannot make.

  frame    attempt to load the target inside an iframe and report whether the browser
           actually rendered it framed — the real-browser test for clickjacking that
           X-Frame-Options / CSP frame-ancestors either does or does not prevent.

Examples
    python browser.py shot   --id INFO-01-home https://target/
    python browser.py render --id RECON-spa   https://target/app --jar evidence/jar
    python browser.py domxss --id HIGH-03-domxss \
        'https://target/search#q=INJECT' --inject INJECT
    python browser.py domxss --id HIGH-03-verify \
        'https://target/search#q=INJECT' --inject INJECT --clean      # fresh-session reproduce
    python browser.py frame  --id MED-07-clickjack https://target/account
"""

import argparse
import json
import sys
import time
import urllib.parse
from pathlib import Path

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

# Reuse the exact scope loader/matcher the rest of the toolchain trusts.
sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from capture import load_scope, host_in_scope
except Exception:  # pragma: no cover - capture.py sits beside this file
    def load_scope(engagement_dir):
        for base in (Path(engagement_dir) if engagement_dir else None, Path.cwd(),
                     Path.cwd().parent):
            if base is None:
                continue
            f = base / "scope.allow"
            if f.exists():
                hosts = {ln.strip().lower() for ln in f.read_text(encoding="utf-8").splitlines()
                         if ln.strip() and not ln.startswith("#")}
                return hosts, f
        return None, None

    def host_in_scope(host, allow):
        host = host.lower().split(":")[0].rstrip(".")
        for a in allow:
            a = a.lower().strip()
            if a.startswith("*."):
                base = a[2:]
                if host == base or host.endswith("." + base):
                    return True
            elif host == a:
                return True
        return False

UA = "Mozilla/5.0 (VAPT-Assessment; authorized-security-testing)"

# Installed before any page script runs. Hooks the dialog primitives and exposes a
# benign marker the payload can call to prove it executed. Nothing here is destructive.
INSTRUMENT = r"""
(() => {
  window.__vapt = { exec: [], dialogs: [], errors: [] };
  window.__vapt_xss__ = function (tag) {
    window.__vapt.exec.push({ tag: String(tag), t: Date.now() });
    return tag;
  };
  for (const name of ['alert', 'confirm', 'prompt']) {
    const orig = window[name];
    window[name] = function (msg) {
      window.__vapt.dialogs.push({ fn: name, msg: String(msg) });
      // do not actually block; swallow the dialog
      return name === 'confirm' ? true : (name === 'prompt' ? '' : undefined);
    };
    window[name].__wrapped_orig = orig;
  }
  window.addEventListener('error', e => {
    window.__vapt.errors.push(String(e.message || e.error || 'error'));
  });
})();
"""


def fail_no_playwright():
    print("ERROR: Playwright is not installed. This harness needs a real browser.\n"
          "  python -m pip install playwright\n"
          "  python -m playwright install chromium", file=sys.stderr)
    return 4


def scope_or_die(url, engagement_dir):
    host = urllib.parse.urlparse(url).hostname or ""
    allow, scope_file = load_scope(engagement_dir)
    if allow is None:
        print("ERROR: no scope.allow found. Create it before browsing:\n"
              "  printf '%s\\n' host1 host2 > scope.allow", file=sys.stderr)
        sys.exit(2)
    if not host_in_scope(host, allow):
        print(f"REFUSED: {host} is not in scope ({scope_file}). "
              f"Allowed: {sorted(allow)}.\nWiden scope only with authorization — "
              f"do not work around this.", file=sys.stderr)
        sys.exit(3)
    return host, scope_file


def load_cookies(context, jar_path, target_url):
    """Feed an LWP cookie jar (login.py's format) into the browser context so
    authenticated DOM testing uses the session already established."""
    import http.cookiejar
    p = Path(jar_path)
    if not p.exists():
        return 0
    jar = http.cookiejar.LWPCookieJar(str(p))
    try:
        jar.load(ignore_discard=True)
    except Exception:
        return 0
    host = urllib.parse.urlparse(target_url).hostname or ""
    cookies = []
    for c in jar:
        cookies.append({
            "name": c.name,
            "value": c.value or "",
            "domain": c.domain or host,
            "path": c.path or "/",
            "secure": bool(c.secure),
        })
    if cookies:
        try:
            context.add_cookies(cookies)
        except Exception as e:
            print(f"  cookie load note: {e}", file=sys.stderr)
    return len(cookies)


def ev_paths(a, suffix):
    ev_dir = Path(a.evidence_dir) if a.evidence_dir else \
        (Path(a.engagement_dir) / "evidence" if a.engagement_dir else Path("evidence"))
    ev_dir.mkdir(parents=True, exist_ok=True)
    return ev_dir / f"{a.id}{suffix}"


def run(a):
    # Scope is enforced FIRST, before we even reach for a browser, so an
    # out-of-scope host is refused whether or not Playwright is installed.
    _, scope_file = scope_or_die(a.url, a.engagement_dir)

    try:
        from playwright.sync_api import sync_playwright
    except Exception:
        return fail_no_playwright()

    record = {
        "id": a.id, "action": a.action, "url": a.url,
        "captured": time.strftime("%Y-%m-%d %H:%M:%S UTC", time.gmtime()),
        "scope_file": str(scope_file), "clean_session": bool(a.clean),
    }

    with sync_playwright() as pw:
        launch_kw = {"headless": not a.headed}
        if getattr(a, "proxy", None):
            launch_kw["proxy"] = {"server": a.proxy}
            record["proxy"] = a.proxy
        browser = pw.chromium.launch(**launch_kw)
        context = browser.new_context(user_agent=UA, ignore_https_errors=True)
        context.add_init_script(INSTRUMENT)

        if a.clean:
            record["session"] = "clean (jar ignored)"
        else:
            n = load_cookies(context, a.jar, a.url)
            record["session"] = f"{n} cookie(s) from {a.jar}" if n else "unauthenticated"

        page = context.new_page()
        console_msgs, xhr = [], []
        page.on("console", lambda m: console_msgs.append(f"{m.type}: {m.text}"[:300]))
        page.on("requestfinished",
                lambda r: xhr.append(r.url) if r.resource_type in ("xhr", "fetch") else None)
        # Auto-dismiss any native dialog that slips past the JS hook.
        page.on("dialog", lambda d: (record.setdefault("native_dialogs", []).append(
            {"type": d.type, "message": d.message}), d.dismiss()))

        try:
            resp = page.goto(a.url, wait_until="networkidle", timeout=a.timeout * 1000)
            record["http_status"] = resp.status if resp else None
        except Exception as e:
            record["nav_error"] = str(e)[:300]
        page.wait_for_timeout(a.settle)

        rc = 0
        if a.action == "shot":
            shot = ev_paths(a, ".png")
            page.screenshot(path=str(shot), full_page=True)
            dom = ev_paths(a, ".dom.html")
            dom.write_text(page.content(), encoding="utf-8")
            record["screenshot"] = str(shot)
            record["dom"] = str(dom)
            record["title"] = page.title()

        elif a.action == "render":
            dom = ev_paths(a, ".dom.html")
            dom.write_text(page.content(), encoding="utf-8")
            links = page.eval_on_selector_all(
                "a[href]", "els => els.map(e => e.href)") or []
            forms = page.eval_on_selector_all(
                "form", "els => els.map(e => ({action:e.action, method:e.method}))") or []
            record.update({
                "dom": str(dom),
                "links": sorted(set(links))[:400],
                "forms": forms,
                "runtime_xhr_endpoints": sorted(set(xhr))[:400],
                "console": console_msgs[:60],
            })

        elif a.action == "crawl":
            import re as _re
            allow, _sf = load_scope(a.engagement_dir)
            # Skip session-destroying links so an authenticated crawl stays authenticated.
            LOGOUT = _re.compile(r"logout|log-out|signout|sign-out|/exit\b|deauth|/logoff", _re.I)
            ev_dir = ev_paths(a, "").parent

            def _norm(u):
                u, _ = urllib.parse.urldefrag(u)
                return u.rstrip("/") or u

            def _in_scope(u):
                h = urllib.parse.urlparse(u).hostname or ""
                return bool(allow) and host_in_scope(h, allow)

            def _harvest(pg):
                links = pg.eval_on_selector_all("a[href]", "els => els.map(e => e.href)") or []
                forms = pg.eval_on_selector_all(
                    "form",
                    "els => els.map(e => ({action: e.action, method: (e.method || 'get'),"
                    " fields: Array.from(e.querySelectorAll('input,select,textarea'))"
                    ".map(x => x.name).filter(Boolean)}))") or []
                return links, forms

            queue, visited = [(_norm(a.url), 0)], set()
            pages, all_ep, external, skipped = [], set(), set(), []
            first = True
            # Non-destructive by design: the crawler only NAVIGATES (GET). It enumerates
            # every form it finds but never submits one — form submission is a test the
            # operator drives deliberately, not a side effect of mapping the surface.
            while queue and len(visited) < a.max_pages:
                url, depth = queue.pop(0)
                nu = _norm(url)
                if nu in visited:
                    continue
                if not _in_scope(url):
                    external.add(urllib.parse.urlparse(url).hostname or url)
                    continue
                if LOGOUT.search(url):
                    skipped.append({"url": url, "why": "logout-like — session preserved"})
                    continue
                visited.add(nu)
                status = None
                try:
                    if first:
                        first = False
                        status = record.get("http_status")  # seed loaded by the top goto
                    else:
                        xhr.clear()
                        r = page.goto(url, wait_until="networkidle", timeout=a.timeout * 1000)
                        status = r.status if r else None
                    page.wait_for_timeout(a.settle)
                    title = page.title()
                    links, forms = _harvest(page)
                except Exception as e:
                    pages.append({"url": url, "depth": depth, "error": str(e)[:200]})
                    continue
                page_xhr = sorted(set(xhr))
                all_ep.update(page_xhr)
                rec_page = {"url": url, "depth": depth, "status": status, "title": title,
                            "forms": forms, "xhr": page_xhr[:50]}
                if a.shots:
                    sp = ev_dir / f"{a.id}-{len(visited):03d}.png"
                    try:
                        page.screenshot(path=str(sp), full_page=True)
                        rec_page["screenshot"] = str(sp)
                    except Exception:
                        pass
                pages.append(rec_page)
                if depth < a.max_depth:
                    for l in links:
                        if _in_scope(l):
                            if _norm(l) not in visited:
                                queue.append((l, depth + 1))
                        else:
                            external.add(urllib.parse.urlparse(l).hostname or l)
            record.update({
                "pages_crawled": len(pages),
                "max_pages": a.max_pages, "max_depth": a.max_depth,
                "forms_total": sum(len(p.get("forms", [])) for p in pages),
                "all_runtime_endpoints": sorted(all_ep)[:400],
                "external_hosts_seen": sorted(external)[:200],
                "skipped": skipped,
                "pages": pages,
            })

        elif a.action == "domxss":
            vapt = page.evaluate("() => window.__vapt || {}") or {}
            body = page.content()
            executed = bool(vapt.get("exec")) or bool(vapt.get("dialogs")) or \
                bool(record.get("native_dialogs"))
            reflected = a.inject and a.inject in body
            record.update({
                "executed": executed,
                "exec_markers": vapt.get("exec", []),
                "js_dialogs": vapt.get("dialogs", []),
                "reflected_raw": bool(reflected),
                "console": console_msgs[:60],
                "js_errors": vapt.get("errors", [])[:20],
            })
            shot = ev_paths(a, ".png")
            page.screenshot(path=str(shot), full_page=True)
            record["screenshot"] = str(shot)
            if executed:
                record["verdict"] = "EXECUTED — client-side script ran in the browser"
                rc = 0
            elif reflected:
                record["verdict"] = ("REFLECTED-ONLY — payload appears in the DOM but did not "
                                     "execute; not a finding without execution")
                rc = 1
            else:
                record["verdict"] = "NOT-REFLECTED — payload absent from the rendered DOM"
                rc = 1

        elif a.action == "frame":
            wrapper = page.context.new_page()
            wrapper.set_content(
                f'<h3>clickjack test</h3><iframe src="{a.url}" '
                f'width="1000" height="700" style="border:2px solid red"></iframe>')
            wrapper.wait_for_timeout(a.settle)
            try:
                framed = wrapper.evaluate(
                    """() => {
                        const f = document.querySelector('iframe');
                        try { return !!(f.contentDocument &&
                            f.contentDocument.body &&
                            f.contentDocument.body.children.length); }
                        catch (e) { return 'cross-origin-opaque:' + e.message; }
                    }""")
            except Exception as e:
                framed = f"eval-error:{e}"
            shot = ev_paths(a, ".png")
            wrapper.screenshot(path=str(shot), full_page=True)
            record.update({"framed_render": framed, "screenshot": str(shot)})
            # A same-origin readable body, or an opaque-but-rendered frame, means the
            # browser DID frame it. The screenshot is the human-verifiable proof.
            record["verdict"] = ("FRAMED — inspect the screenshot; if the target UI is visible "
                                 "the framing defence is absent or ineffective"
                                 if framed and "error" not in str(framed)
                                 else "NOT-FRAMED / blocked by the browser")

        browser.close()

    out = ev_paths(a, ".json")
    out.write_text(json.dumps(record, indent=2), encoding="utf-8")

    print(f"CAPTURED  {out}")
    for k in ("http_status", "session", "verdict", "title", "framed_render"):
        if k in record:
            print(f"  {k:14}: {record[k]}")
    if a.action == "render":
        print(f"  links         : {len(record.get('links', []))}")
        print(f"  runtime XHR   : {len(record.get('runtime_xhr_endpoints', []))} endpoint(s)")
    if a.action == "crawl":
        print(f"  pages crawled : {record.get('pages_crawled')}  (budget {a.max_pages}, depth {a.max_depth})")
        print(f"  forms found   : {record.get('forms_total')}  (enumerated, NOT submitted)")
        print(f"  runtime XHR   : {len(record.get('all_runtime_endpoints', []))} endpoint(s)")
        print(f"  external hosts: {len(record.get('external_hosts_seen', []))} (not visited — feed to scope review)")
        if record.get("skipped"):
            print(f"  skipped       : {len(record['skipped'])} logout-like link(s)")
    if record.get("screenshot"):
        print(f"  screenshot    : {record['screenshot']}")
    print(f"  -> cite this artifact in the finding's validation.evidence_file")
    return rc


def main():
    ap = argparse.ArgumentParser(description="Scope-enforcing headless-browser harness")
    ap.add_argument("action", choices=["shot", "render", "domxss", "frame", "crawl"])
    ap.add_argument("url")
    ap.add_argument("--id", required=True, help="evidence id, e.g. HIGH-03-domxss")
    ap.add_argument("--inject", help="domxss: the marker string present in the URL, so "
                                     "reflection can be distinguished from execution")
    ap.add_argument("--jar", default="evidence/jar", help="LWP cookie jar from login.py")
    ap.add_argument("--clean", action="store_true",
                    help="fresh context, ignore the jar — the verifier's reproduce mode")
    ap.add_argument("--headed", action="store_true", help="show the browser (debug)")
    ap.add_argument("--max-pages", type=int, default=40, help="crawl: page budget")
    ap.add_argument("--max-depth", type=int, default=3, help="crawl: link depth budget")
    ap.add_argument("--shots", action="store_true", help="crawl: screenshot every page")
    ap.add_argument("--timeout", type=int, default=30, help="navigation timeout (s)")
    ap.add_argument("--settle", type=int, default=1500, help="post-load settle (ms)")
    ap.add_argument("--engagement-dir", help="where scope.allow and evidence/ live")
    ap.add_argument("--evidence-dir", help="override evidence output dir")
    ap.add_argument("--proxy", help="route the browser through this proxy, e.g. "
                                    "http://127.0.0.1:8080 — for targets reachable only via "
                                    "an intercepting proxy. Scope is still enforced on the URL host.")
    a = ap.parse_args()
    return run(a)


if __name__ == "__main__":
    sys.exit(main())
