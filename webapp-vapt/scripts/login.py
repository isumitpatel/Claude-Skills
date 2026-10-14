#!/usr/bin/env python3
"""
Generic authentication probe and session establisher — works against any web application.

Two jobs, for ANY target:

  1. --probe : dissect a login surface without submitting anything. Reports every form,
               every field, all hidden tokens (CSRF/nonce/salt), the framework fingerprint,
               whether a password input actually exists, and any server-rendered hidden flag
               that appears to GATE the credential check.

  2. --url   : establish an authenticated session. Carries over every hidden field from the
               rendered page (so CSRF/nonce/one-time tokens survive), submits, then decides
               success from multiple independent signals rather than the status code alone.

Flavors are auto-detected; override with --flavor when detection is wrong:
    form   standard HTML form POST (default for most apps)
    json   JSON API login (send --json body)
    apex   Oracle APEX / ORDS (p_json envelope + per-item `ck` HMACs)

Examples
    python login.py --probe https://target/login
    python login.py --url https://target/login --user alice --password 'Secret1!'
    python login.py --url https://target/api/login --flavor json \
        --json '{"email":"alice@example.test","password":"Secret1!"}'
    # control test — a never-registered identity MUST fail:
    python login.py --url https://target/login --user poc_nobody_9f3a@example.test --password x

Standard library only. Cookies persist in --jar (default: evidence/jar).
"""

import argparse
import html
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import http.cookiejar
from pathlib import Path

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

UA = "Mozilla/5.0 (VAPT-Assessment; authorized-security-testing)"

# Field-name heuristics -------------------------------------------------------
USER_HINTS = re.compile(r"user|email|login|account|uid|identifier|principal", re.I)
PASS_HINTS = re.compile(r"pass|pwd|secret|credential", re.I)
CSRF_HINTS = re.compile(r"csrf|xsrf|nonce|token|salt|authenticity|verific|state|_wpnonce", re.I)
# A gating flag names a credential concept AND holds a boolean-ish value.
GATE_NAME = re.compile(r"password|credential|auth|mfa|otp|2fa|verify|challenge", re.I)
GATE_NOISE = re.compile(r"help|text|label|message|title|hint|desc|placeholder", re.I)
BOOLISH = {"y", "n", "0", "1", "true", "false", "yes", "no", "on", "off"}

FRAMEWORKS = [
    ("Oracle APEX / ORDS", re.compile(r"wwv_flow|apex\.env|/i/\d+\.\d+|ORA_WWV", re.I)),
    ("Django", re.compile(r"csrfmiddlewaretoken|__admin_media_prefix__", re.I)),
    ("Rails", re.compile(r"authenticity_token|csrf-param", re.I)),
    ("Laravel", re.compile(r"_token[\"']|laravel_session|XSRF-TOKEN", re.I)),
    ("ASP.NET", re.compile(r"__VIEWSTATE|__EVENTVALIDATION|aspnetForm", re.I)),
    ("Spring Security", re.compile(r"_csrf|j_spring_security_check|JSESSIONID", re.I)),
    ("WordPress", re.compile(r"wp-login|wp-submit|wordpress_", re.I)),
    ("Keycloak", re.compile(r"kc-form-login|keycloak", re.I)),
]


# ---------------------------------------------------------------- HTTP layer
def build_opener(jar_path, follow=False):
    jar = http.cookiejar.LWPCookieJar(str(jar_path))
    if Path(jar_path).exists():
        try:
            jar.load(ignore_discard=True)
        except Exception:
            pass
    handlers = [urllib.request.HTTPCookieProcessor(jar)]
    if not follow:
        class NoRedirect(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, *a, **k):
                return None
        handlers.append(NoRedirect)
    op = urllib.request.build_opener(*handlers)
    op.addheaders = [("User-Agent", UA)]
    return op, jar


def fetch(opener, url, data=None, ctype=None, referer=None):
    req = urllib.request.Request(url, data=data)
    if data is not None:
        req.add_header("Content-Type", ctype or "application/x-www-form-urlencoded")
    if referer:
        req.add_header("Referer", referer)
    try:
        r = opener.open(req, timeout=30)
        return r.getcode(), dict(r.headers), r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read().decode("utf-8", "replace")


# ---------------------------------------------------------------- parsing
def attr(tag, name):
    m = re.search(r'%s\s*=\s*"([^"]*)"' % re.escape(name), tag, re.I) or \
        re.search(r"%s\s*=\s*'([^']*)'" % re.escape(name), tag, re.I)
    return html.unescape(m.group(1)) if m else ""


def parse_forms(body):
    """Return [{action, method, fields:[{name,value,type,tag}]}] for every form."""
    forms = []
    for fm in re.finditer(r"<form\b(.*?)>(.*?)</form>", body, re.S | re.I):
        head, inner = fm.group(1), fm.group(2)
        fields = []
        for tm in re.finditer(r"<(input|select|textarea)\b([^>]*)>", inner, re.I):
            tag, a = tm.group(1).lower(), tm.group(2)
            n = attr(a, "name")
            if not n:
                continue
            fields.append({"name": n, "value": attr(a, "value"),
                           "type": (attr(a, "type") or ("text" if tag == "input" else tag)).lower(),
                           "id": attr(a, "id")})
        forms.append({"action": attr(head, "action"), "method": (attr(head, "method") or "GET").upper(),
                      "id": attr(head, "id"), "fields": fields})
    return forms


def detect_framework(body, headers):
    hits = [name for name, pat in FRAMEWORKS if pat.search(body)]
    ck = headers.get("Set-Cookie", "")
    for name, pat in FRAMEWORKS:
        if pat.search(ck) and name not in hits:
            hits.append(name)
    return hits


def pick_login_form(forms):
    """The form containing a password field, else the one with the most user-ish fields."""
    for f in forms:
        if any(x["type"] == "password" for x in f["fields"]):
            return f
    best, score = None, -1
    for f in forms:
        s = sum(1 for x in f["fields"] if USER_HINTS.search(x["name"]))
        if s > score:
            best, score = f, s
    return best


def find_gates(fields):
    out = []
    for f in fields:
        if f["type"] not in ("hidden",):
            continue
        if GATE_NAME.search(f["name"]) and not GATE_NOISE.search(f["name"]):
            if f["value"].strip().lower() in BOOLISH:
                out.append(f)
    return out


# ---------------------------------------------------------------- APEX flavor
def apex_ck(body, name):
    m = re.search(r'data-for="%s"[^>]*value="([^"]*)"' % re.escape(name), body) or \
        re.search(r'value="([^"]*)"[^>]*data-for="%s"' % re.escape(name), body)
    return html.unescape(m.group(1)) if m else None


def apex_by_id(body, i):
    m = re.search(r'id="%s"[^>]*value="([^"]*)"' % re.escape(i), body) or \
        re.search(r'value="([^"]*)"[^>]*id="%s"' % re.escape(i), body)
    return html.unescape(m.group(1)) if m else ""


def build_apex_body(body, form, user, password, user_field, pass_field):
    values = {f["name"]: f["value"] for f in form["fields"] if f["name"].startswith("F")}
    if user_field:
        values[user_field] = user
    if pass_field and password is not None:
        values[pass_field] = password

    def entry(n, v):
        d = {"n": n, "v": v}
        c = apex_ck(body, n)
        if c is not None:
            d["ck"] = c
        return d

    pj = {"pageItems": {"itemsToSubmit": [entry(n, v) for n, v in values.items()],
                        "protected": apex_by_id(body, "pPageItemsProtected"),
                        "rowVersion": "", "formRegionChecksums": []},
          "salt": apex_by_id(body, "pSalt")}
    get = lambda n: next((f["value"] for f in form["fields"] if f["name"] == n), "")
    return "&".join([
        "p_flow_id=" + get("p_flow_id"),
        "p_flow_step_id=" + get("p_flow_step_id"),
        "p_instance=" + get("p_instance"),
        "p_page_submission_id=" + urllib.parse.quote(get("p_page_submission_id"), safe=""),
        "p_request=LOGIN_BUTTON", "p_reload_on_submit=A",
        "p_json=" + urllib.parse.quote(json.dumps(pj, separators=(",", ":")), safe=""),
    ])


# ---------------------------------------------------------------- probe
def probe(opener, url):
    code, hdrs, body = fetch(opener, url)
    forms = parse_forms(body)
    fw = detect_framework(body, hdrs)

    print(f"HTTP {code}   {len(body)} bytes   {url}")
    print(f"framework signals : {', '.join(fw) if fw else '(none matched)'}")
    print(f"forms found       : {len(forms)}")
    print()

    has_pw_anywhere = False
    for i, f in enumerate(forms):
        print(f"--- form[{i}] {f['method']} {f['action'] or '(self)'}  id={f['id'] or '-'}")
        for x in f["fields"]:
            role = ""
            if x["type"] == "password":
                role, has_pw_anywhere = "  <- PASSWORD", True
            elif USER_HINTS.search(x["name"]) and x["type"] in ("text", "email"):
                role = "  <- username?"
            elif CSRF_HINTS.search(x["name"]):
                role = "  <- CSRF/nonce (must be carried over)"
            v = x["value"] if len(x["value"]) < 46 else x["value"][:43] + "..."
            print(f"    {x['type']:9} {x['name']:38} = {v!r}{role}")
        print()

    login = pick_login_form(forms)
    if login:
        uf = next((x["name"] for x in login["fields"]
                   if x["type"] in ("text", "email") and USER_HINTS.search(x["name"])), None)
        pf = next((x["name"] for x in login["fields"] if x["type"] == "password"), None)
        print(f"likely login form : {login['method']} {login['action'] or '(self)'}")
        print(f"  username field  : {uf or '(not identified)'}")
        print(f"  password field  : {pf or '*** NONE ***'}")

    print(f"\npassword input anywhere on page : {'YES' if has_pw_anywhere else '*** NO ***'}")

    gates = [g for f in forms for g in find_gates(f["fields"])]
    if gates:
        print("\n!! Server-rendered flags that may GATE the credential check:")
        for g in gates:
            off = g["value"].strip().lower() in ("n", "0", "false", "no", "off")
            print(f"   {g['name']} = {g['value']!r}"
                  + ("   <- credential check may be DISABLED" if off else ""))
        print("   These are rendered by the SERVER. A tamper-protection control that stops")
        print("   you changing them does NOT make the rendered value safe. Read the value.")

    if not has_pw_anywhere:
        print("\n!! No password input on this page. Before concluding 'passwordless',")
        print("   rule out a two-step flow and an SSO/IdP hand-off by actually submitting.")
        print("   Then run the CONTROL TEST with a never-registered username — if that")
        print("   authenticates too, the finding is arbitrary identity forgery, not just")
        print("   a missing password. See references/validation-protocol.md.")
    return forms


# ---------------------------------------------------------------- login
def looks_authenticated(code, hdrs, body, before_cookies, jar):
    """Multiple independent signals — never trust the status code alone."""
    signals = []
    new = {c.name for c in jar} - before_cookies
    session_like = [n for n in new if re.search(r"sess|sid|auth|token|jwt|ORA_WWV|JSESSION", n, re.I)]
    if session_like:
        signals.append(f"new session cookie: {', '.join(sorted(session_like))}")
    if code in (301, 302, 303, 307) and hdrs.get("Location"):
        loc = hdrs["Location"]
        if not re.search(r"login|signin|auth/|error|denied", loc, re.I):
            signals.append(f"redirect away from login -> {loc}")
    if body:
        if re.search(r"logout|sign\s?out|my account|dashboard", body, re.I) and \
           not re.search(r"<input[^>]+type=\"password\"", body, re.I):
            signals.append("post-auth markers present, no password field")
    return signals


def login(opener, jar, url, user, password, flavor, json_body,
          user_field, pass_field, success_url):
    code, hdrs, body = fetch(opener, url)
    if code >= 400 and not json_body:
        print(f"could not load login page (HTTP {code})", file=sys.stderr)
        return 2

    fw = detect_framework(body, hdrs)
    if flavor == "auto":
        flavor = "apex" if any("APEX" in f for f in fw) else ("json" if json_body else "form")
    print(f"flavor            : {flavor}" + (f"   (signals: {', '.join(fw)})" if fw else ""))

    before = {c.name for c in jar}

    if flavor == "json":
        if not json_body:
            print("--flavor json requires --json '<body>'", file=sys.stderr)
            return 2
        action = url
        code, hdrs, rbody = fetch(opener, action, json_body.encode(), "application/json", url)
    else:
        forms = parse_forms(body)
        form = pick_login_form(forms)
        if not form:
            print("no login form found; use --flavor json or --user-field/--pass-field",
                  file=sys.stderr)
            return 2
        uf = user_field or next((x["name"] for x in form["fields"]
                                 if x["type"] in ("text", "email") and USER_HINTS.search(x["name"])), None)
        pf = pass_field or next((x["name"] for x in form["fields"] if x["type"] == "password"), None)
        if not uf:
            print("could not identify the username field; pass --user-field", file=sys.stderr)
            return 2
        action = urllib.parse.urljoin(url, form["action"] or url)

        if flavor == "apex":
            payload = build_apex_body(body, form, user, password, uf, pf)
        else:
            # carry over EVERY field, then override the credentials
            data = {}
            for x in form["fields"]:
                if x["type"] in ("submit", "button", "image") and x["name"] not in (uf, pf):
                    continue
                data[x["name"]] = x["value"]
            data[uf] = user
            if pf and password is not None:
                data[pf] = password
            carried = [k for k in data if CSRF_HINTS.search(k)]
            if carried:
                print(f"carried tokens    : {', '.join(carried)}")
            payload = urllib.parse.urlencode(data)

        code, hdrs, rbody = fetch(opener, action, payload.encode(), None, url)

    print(f"POST              : {action.split('?')[0]}")
    print(f"  user submitted  : {user!r}   password sent: "
          f"{'yes' if (password is not None and flavor != 'json') else ('in json' if json_body else 'NO')}")
    print(f"  HTTP            : {code}")
    if hdrs.get("Location"):
        print(f"  Location        : {hdrs['Location']}")

    if re.search(r"state protection violation|invalid checksum|csrf", rbody or "", re.I):
        print("  RESULT          : MALFORMED REQUEST (anti-tamper / CSRF control rejected it)")
        print("                    This is NOT an auth rejection — the app's protection is")
        print("                    working and your submission was incomplete. Re-check that")
        print("                    every hidden token was carried over.")
        return 3

    signals = looks_authenticated(code, hdrs, rbody, before, jar)
    for s in signals:
        print(f"  signal          : {s}")

    # ---- Verification is DECISIVE and overrides the heuristics ----------------
    # A session cookie plus a redirect away from the login page is NOT proof: an
    # application can issue a cookie and still refuse to authenticate the
    # principal, bouncing the follow-up request straight back to the login page.
    # Trusting the heuristics alone produces false Critical findings.
    verify = success_url or hdrs.get("Location")
    if verify:
        v = urllib.parse.urljoin(action, verify)
        # Share the SAME in-memory jar: the session cookie issued a moment ago has
        # not been written to disk yet, so an opener built from the file would send
        # the request unauthenticated and wrongly report a rejection.
        opener_f = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
        opener_f.addheaders = [("User-Agent", UA)]
        c2, h2, b2 = fetch(opener_f, v)
        print(f"  verified GET    : HTTP {c2} {v}")

        who = re.search(r'(?:APP_USER|username|userName|user_name|current_user)"?\s*[:=]\s*"([^"]{1,80})"',
                        b2 or "")
        principal = who.group(1) if who else None
        anon = principal is not None and principal.strip().lower() in (
            "nobody", "anonymous", "guest", "null", "none", "")
        back_at_login = bool(re.search(
            r"<title>\s*(log\s?in|sign\s?in)\b|type=\"password\"|login_page|/login\b",
            b2 or "", re.I))

        if principal:
            print(f"    principal     : {principal}")

        if anon or (back_at_login and not (principal and not anon)):
            print("  RESULT          : NOT AUTHENTICATED")
            print("                    A session cookie was issued and the POST redirected away")
            print("                    from the login page, but the follow-up request landed back")
            print("                    on a login surface" +
                  (f" with principal {principal!r}" if principal else "") + ".")
            print("                    The credential was rejected downstream. Do NOT report this")
            print("                    as an authentication bypass.")
            return 1

        print("  RESULT          : *** AUTHENTICATED ***")
        if principal and user and principal.lower() == user.lower():
            print("    CONFIRMED     : session principal equals the submitted string")
        elif not principal:
            print("    NOTE          : no principal field found in the response; confirm by hand")
            print("                    that this page is genuinely an authenticated view.")
        return 0

    # No verification URL supplied — refuse to declare success on heuristics alone.
    if signals:
        print("  RESULT          : INCONCLUSIVE (heuristic signals only)")
        print("                    Re-run with --success-url <authenticated-page> to verify.")
        print("                    A cookie plus a redirect is not proof of authentication.")
        return 3

    msg = re.search(r"(invalid|incorrect|not exist|denied|failed|wrong)[^<\n]{0,90}", rbody or "", re.I)
    print(f"  RESULT          : rejected{' - ' + msg.group(0).strip() if msg else ''}")
    return 1


def main():
    ap = argparse.ArgumentParser(description="Generic login prober / session establisher")
    ap.add_argument("--probe", metavar="URL", help="dissect a login page and exit")
    ap.add_argument("--url", help="login page (form flavors) or login endpoint (json flavor)")
    ap.add_argument("--user", default="")
    ap.add_argument("--password", default=None)
    ap.add_argument("--flavor", default="auto", choices=["auto", "form", "json", "apex"])
    ap.add_argument("--json", dest="json_body", help="raw JSON body for --flavor json")
    ap.add_argument("--user-field", help="override the username field name")
    ap.add_argument("--pass-field", help="override the password field name")
    ap.add_argument("--success-url", help="URL to GET afterwards to prove the session works")
    ap.add_argument("--jar", default="evidence/jar", help="cookie jar path")
    a = ap.parse_args()

    Path(a.jar).parent.mkdir(parents=True, exist_ok=True)
    opener, jar = build_opener(a.jar)
    try:
        if a.probe:
            probe(opener, a.probe)
            return 0
        if not a.url:
            ap.error("--url is required (or use --probe)")
        return login(opener, jar, a.url, a.user, a.password, a.flavor, a.json_body,
                     a.user_field, a.pass_field, a.success_url)
    finally:
        try:
            jar.save(ignore_discard=True)
        except Exception:
            pass


if __name__ == "__main__":
    sys.exit(main())
