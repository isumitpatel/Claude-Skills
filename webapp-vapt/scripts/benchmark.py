#!/usr/bin/env python3
"""
Capability benchmark — does the toolchain still catch what it claims to catch?

`verify_skill.py` checks the skill is structurally intact (no broken links, no orphaned files).
It cannot tell you whether the *detection* still works. This harness answers the other question:
given a target with a known vulnerability, do the skill's tools produce the right verdict — and,
just as important, do they produce the right NEGATIVE verdict on a safe control?

It is a regression test for the methodology, not a scanner for real targets. Every case ships
its own self-contained vulnerable (and safe-control) page, served on loopback, so the benchmark
needs no external target and touches no real host. A drop in the score after a change to a tool
or a reference is the signal that the change broke a detection — the thing an integrity check
never sees.

Design mirrors the skill's own discipline:
  - Every vulnerable case has a matching SAFE control. A tool that fires on both is useless; the
    benchmark fails a case unless the tool says EXECUTED/positive on the vuln AND not-positive on
    the control. This is the negative-control rule the methodology demands, applied to the tools.
  - It drives the real scripts (browser.py, capture.py) exactly as an engagement would, so it
    measures the shipped tools, not a reimplementation.
  - Misses are written to a report the operator feeds into PROPOSALS.md — the same learning loop
    the rest of the skill uses.

Usage
    python scripts/benchmark.py                 # run all cases, print scorecard
    python scripts/benchmark.py --json out.json # also write a machine-readable report
    python scripts/benchmark.py --only domxss   # run one case family

Cases (extend CASES below as the skill grows):
    domxss   browser.py domxss must say EXECUTED on an innerHTML sink, REFLECTED-ONLY on textContent
    crawl    browser.py crawl must enumerate linked pages and forms, skip logout, not leave scope
    scope    capture.py / browser.py must REFUSE an out-of-scope host (exit 3)
"""

import argparse
import json
import subprocess
import sys
import tempfile
import threading
import time
from http.server import HTTPServer, BaseHTTPRequestHandler
from pathlib import Path

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

ROOT = Path(__file__).resolve().parent
BROWSER = ROOT / "browser.py"
CAPTURE = ROOT / "capture.py"

# --- self-contained test pages ------------------------------------------------
PAGES = {
    "/domxss_vuln.html":
        "<!doctype html><body><div id=o></div><script>"
        "document.getElementById('o').innerHTML="
        "decodeURIComponent(location.hash.slice(1));</script></body>",
    "/domxss_safe.html":
        "<!doctype html><body><div id=o></div><script>"
        "document.getElementById('o').textContent="
        "decodeURIComponent(location.hash.slice(1));</script></body>",
    "/index.html":
        "<!doctype html><body><h1>home</h1>"
        "<a href='/p1.html'>1</a><a href='/logout'>out</a>"
        "<a href='https://out-of-scope.example/x'>ext</a>"
        "<form action='/s' method='get'><input name='q'></form>"
        "<script>fetch('/api/x')</script></body>",
    "/p1.html": "<!doctype html><body><h1>p1</h1></body>",
}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("#")[0].split("?")[0]
        if path == "/":
            path = "/index.html"
        body = PAGES.get(path)
        if body is None:
            self.send_response(404); self.end_headers(); return
        b = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def log_message(self, *a):
        pass


def serve():
    srv = HTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv, srv.server_address[1]


def run(cmd, cwd):
    p = subprocess.run([sys.executable, *cmd], cwd=cwd,
                       capture_output=True, text=True, timeout=120)
    return p.returncode, p.stdout + p.stderr


def read_json(engagement, cid):
    f = engagement / "evidence" / f"{cid}.json"
    return json.loads(f.read_text(encoding="utf-8")) if f.exists() else {}


# --- cases: each returns (passed: bool, detail: str) ---------------------------
def case_domxss(eng, port):
    base = f"http://127.0.0.1:{port}"
    payload = "<img src=x onerror=window.__vapt_xss__('b')>MARK"
    rc_v, _ = run([str(BROWSER), "domxss", f"{base}/domxss_vuln.html#{payload}",
                   "--id", "bm-domxss-vuln", "--inject", "MARK", "--engagement-dir", "."], eng)
    rc_s, _ = run([str(BROWSER), "domxss", f"{base}/domxss_safe.html#{payload}",
                   "--id", "bm-domxss-safe", "--inject", "MARK", "--engagement-dir", "."], eng)
    v = read_json(eng, "bm-domxss-vuln").get("executed")
    s = read_json(eng, "bm-domxss-safe").get("executed")
    ok = (v is True) and (s is False)
    return ok, f"vuln executed={v} (want True), safe executed={s} (want False)"


def case_crawl(eng, port):
    base = f"http://127.0.0.1:{port}"
    run([str(BROWSER), "crawl", f"{base}/", "--id", "bm-crawl",
         "--engagement-dir", ".", "--max-depth", "2"], eng)
    d = read_json(eng, "bm-crawl")
    pages = {p["url"].split(str(port))[-1] for p in d.get("pages", [])}
    ext = d.get("external_hosts_seen", [])
    skipped = [s["url"] for s in d.get("skipped", [])]
    forms = d.get("forms_total", 0)
    ok = ("/p1.html" in pages and forms >= 1
          and any("out-of-scope" in e for e in ext)
          and any("logout" in s for s in skipped))
    return ok, (f"pages={sorted(pages)} forms={forms} "
                f"external={ext} skipped_logout={bool(skipped)}")


def case_scope(eng, port):
    rc_b, _ = run([str(BROWSER), "shot", "https://out-of-scope.example/",
                   "--id", "bm-scope-b", "--engagement-dir", "."], eng)
    rc_c, _ = run([str(CAPTURE), "https://out-of-scope.example/",
                   "--id", "bm-scope-c", "--engagement-dir", "."], eng)
    ok = (rc_b == 3) and (rc_c == 3)
    return ok, f"browser.py exit={rc_b} (want 3), capture.py exit={rc_c} (want 3)"


CASES = {"domxss": case_domxss, "crawl": case_crawl, "scope": case_scope}


def main():
    ap = argparse.ArgumentParser(description="Capability benchmark for the VAPT toolchain")
    ap.add_argument("--only", choices=list(CASES), help="run one case family")
    ap.add_argument("--json", dest="json_out", help="write a machine-readable report here")
    a = ap.parse_args()

    srv, port = serve()
    time.sleep(0.3)
    results = []
    with tempfile.TemporaryDirectory() as tmp:
        eng = Path(tmp)
        (eng / "scope.allow").write_text("127.0.0.1\n", encoding="utf-8")
        (eng / "evidence").mkdir()
        cases = {a.only: CASES[a.only]} if a.only else CASES
        for name, fn in cases.items():
            try:
                ok, detail = fn(eng, port)
            except Exception as e:
                ok, detail = False, f"ERROR: {e}"
            results.append({"case": name, "pass": ok, "detail": detail})
    srv.shutdown()

    passed = sum(1 for r in results if r["pass"])
    total = len(results)
    print("=" * 60)
    print("  VAPT CAPABILITY BENCHMARK")
    print("=" * 60)
    for r in results:
        print(f"  [{'PASS' if r['pass'] else 'FAIL'}]  {r['case']:10} {r['detail']}")
    print("-" * 60)
    print(f"  SCORE: {passed}/{total}")
    if passed < total:
        print("\n  MISSES — feed each into PROPOSALS.md as a regression:")
        for r in results:
            if not r["pass"]:
                print(f"    - {r['case']}: {r['detail']}")
    print("=" * 60)

    if a.json_out:
        Path(a.json_out).write_text(json.dumps(
            {"score": f"{passed}/{total}", "results": results,
             "ran_at": time.strftime("%Y-%m-%d %H:%M:%S UTC", time.gmtime())},
            indent=2), encoding="utf-8")
        print(f"  report: {a.json_out}")

    return 0 if passed == total else 1


if __name__ == "__main__":
    sys.exit(main())
