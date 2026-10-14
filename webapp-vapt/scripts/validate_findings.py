#!/usr/bin/env python3
"""
Phase 13 verification gate.

Hard-fails a findings.json that would produce an untrustworthy report:
unvalidated findings, missing PoC/control-test/root-cause/retest criteria,
severity/CVSS mismatches, unsanitized secrets, broken chain references,
and internally inconsistent counts.

Usage:
    python validate_findings.py <path-to-findings.json> [--strict]

Exit codes:
    0  clean (warnings may still be printed)
    1  blocking violations found
    2  file/parse error
"""

import argparse
import json
import re
import sys
import time
from pathlib import Path

# Windows consoles default to a legacy code page; force UTF-8 so the report's
# typographic characters survive to stdout instead of becoming mojibake.
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

SEVERITIES = ("critical", "high", "medium", "low")
REPORTABLE_STATUS = ("Confirmed exploited", "Confirmed", "Fixed",
                     "Partially Fixed", "Open", "Risk Accepted")

CVSS_BANDS = {
    "critical": (9.0, 10.0),
    "high": (7.0, 8.9),
    "medium": (4.0, 6.9),
    "low": (0.1, 3.9),
}

REQUIRED_FIELDS = [
    "id", "title", "severity", "status", "endpoint", "description",
    "technical_details", "steps_to_reproduce", "poc", "impact_bullets",
    "remediation", "retest_criteria",
]

REQUIRED_VALIDATION = ["verdict", "reproductions", "control_test"]

CVSS_VECTOR_RE = re.compile(
    r"^CVSS:3\.[01]/AV:[NALP]/AC:[LH]/PR:[NLH]/UI:[NR]/S:[UC]"
    r"/C:[NLH]/I:[NLH]/A:[NLH]$"
)

# Patterns that suggest unsanitized secrets made it into the report data.
SECRET_PATTERNS = [
    (re.compile(r"eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}"),
     "full JWT (redact to eyJ...REDACTED)"),
    (re.compile(r"AKIA[0-9A-Z]{16}"), "AWS access key id"),
    (re.compile(r"\bsk_live_[0-9a-zA-Z]{16,}"), "Stripe live secret key"),
    (re.compile(r"\bgh[pousr]_[A-Za-z0-9]{30,}"), "GitHub token"),
    (re.compile(r"AIza[0-9A-Za-z_-]{35}"), "Google API key"),
    (re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"), "private key block"),
    (re.compile(r"\$2[aby]\$\d{2}\$[./A-Za-z0-9]{53}"), "bcrypt hash"),
    (re.compile(r"xox[baprs]-[A-Za-z0-9-]{10,}"), "Slack token"),
]

ID_RE = re.compile(r"^(CRITICAL|HIGH|MEDIUM|LOW)-(\d{3})$")

# Abbreviated ID patterns for autofix expansion (gap: MED-001 should be MEDIUM-001)
ABBREV_MAP = {"CRIT": "CRITICAL", "HI": "HIGH", "MED": "MEDIUM", "LO": "LOW"}
ABBREV_RE = re.compile(r"^(CRIT|HI|MED|LO)-(\d{3})$", re.I)

# Report-spec phase label keywords for soft validation
PHASE_KEYWORDS = [
    "scope", "surface", "discovery", "passive", "reconnaissance",
    "active", "enumeration", "technology", "profiling", "authentication",
    "session", "authorization", "access control", "input", "validation",
    "business logic", "data protection", "api", "reporting",
    "remediation", "verification",
]

VALID_PARAM_LOCATIONS = {
    "request_body", "query", "path", "header", "cookie",
    "multipart", "graphql", "websocket", "url", "json_body",
    "request_header", "response_header", "javascript_source",
    "n/a", "none", "form_field", "xml_body",
}

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".bmp"}

HEDGE_TERMS = ("could potentially", "may enable", "provides a path toward",
               "combined with", "increases the impact", "potentially")


class Report:
    def __init__(self):
        self.errors = []
        self.warnings = []

    def err(self, where, msg):
        self.errors.append(f"{where}: {msg}")

    def warn(self, where, msg):
        self.warnings.append(f"{where}: {msg}")


def walk_strings(node, path="$"):
    """Yield (json_path, string) for every string in the document."""
    if isinstance(node, str):
        yield path, node
    elif isinstance(node, dict):
        for k, v in node.items():
            yield from walk_strings(v, f"{path}.{k}")
    elif isinstance(node, list):
        for i, v in enumerate(node):
            yield from walk_strings(v, f"{path}[{i}]")


def check_secrets(data, rep):
    for path, text in walk_strings(data):
        for pattern, label in SECRET_PATTERNS:
            if pattern.search(text):
                rep.err(path, f"unsanitized secret detected — {label}")


def check_engagement(data, rep):
    eng = data.get("engagement")
    if not isinstance(eng, dict):
        rep.err("engagement", "missing or not an object")
        return
    for field in ("report_id", "target", "client_company", "assessed_by",
                  "authorization", "issued"):
        if not eng.get(field):
            rep.err(f"engagement.{field}", "required and must be non-empty")
    for field in ("classification", "methodology", "window_start", "window_end"):
        if not eng.get(field):
            rep.warn(f"engagement.{field}",
                     "missing — this field renders on the report cover page")

    if not data.get("scope", {}).get("in_scope"):
        rep.err("scope.in_scope", "at least one in-scope asset is required")

    if not eng.get("authorization"):
        rep.err("engagement.authorization",
                "authorizing party must be recorded before a report is produced")

    # ---- the gate record replaces mid-engagement questions -------------------
    # Nothing is asked after the gate, so the gate record IS the audit trail.
    # These checks are the mechanical substitute for those check-ins: if a
    # decision was taken silently instead of recorded, the build stops here.
    scope = data.get("scope") or {}
    if not scope.get("out_of_scope"):
        rep.warn("scope.out_of_scope", "missing — state what was excluded "
                 "so the reader knows the assessment boundary")
    limits = " ".join(scope.get("limitations") or []).lower()
    sp = scope.get("scope_pattern") or ""
    blob = (limits + " " + sp + " " + " ".join(scope.get("in_scope") or []) + " " +
            " ".join(scope.get("out_of_scope") or [])).lower()

    if not re.search(r"single host|estate|chains from|scope pattern", blob):
        rep.err("scope",
                "no SCOPE PATTERN recorded. State which was agreed at the gate — "
                "'single host', 'estate', or 'this host + what chains from it'. "
                "Every later decision about a discovered host derives from it, and "
                "without it the reader cannot tell whether an untested host was "
                "out of scope or simply missed.")

    if not scope.get("limitations"):
        rep.err("scope.limitations",
                "required — record what was NOT tested and why. This is where the "
                "defaults applied for anything the gate did not specify are disclosed.")

    # A silently narrowed scope is the failure mode that removing check-ins
    # introduces. Catch it: more hosts found than tested, with no explanation.
    cov = data.get("coverage") or {}
    henum, htest = cov.get("hosts_enumerated"), cov.get("hosts_tested")
    if not isinstance(henum, int):
        rep.warn("coverage.hosts_enumerated",
                 "missing — record how many hosts were discovered")
    if not isinstance(htest, int):
        rep.warn("coverage.hosts_tested",
                 "missing — record how many hosts were actively tested")
    if isinstance(henum, int) and isinstance(htest, int) and henum > htest:
        if not re.search(r"not tested|untested|out of scope|not probed|excluded",
                         limits):
            rep.err("coverage.hosts_enumerated",
                    f"{henum} hosts enumerated but only {htest} tested, and "
                    f"scope.limitations does not explain the {henum - htest} "
                    f"untested. An unexplained gap between found and tested reads "
                    f"to the client as 'assessed and clean'. Name them.")


def check_finding(f, idx, rep, seen_ids):
    fid = f.get("id") or f"findings[{idx}]"
    where = f"findings[{idx}] ({fid})"

    for field in REQUIRED_FIELDS:
        val = f.get(field)
        if val is None or (isinstance(val, (str, list)) and len(val) == 0):
            rep.err(where, f"missing required field '{field}'")

    # --- id ---
    m = ID_RE.match(f.get("id", ""))
    if not m:
        rep.err(where, "id must match <SEVERITY>-<NNN>, e.g. CRITICAL-001")
    elif f.get("severity") and m.group(1).lower() != f.get("severity", "").lower():
        rep.err(where, f"id prefix '{m.group(1)}' disagrees with severity "
                       f"'{f.get('severity')}'")
    if f.get("id") in seen_ids:
        rep.err(where, f"duplicate finding id '{f.get('id')}'")
    seen_ids.add(f.get("id"))

    # --- severity / status ---
    sev = (f.get("severity") or "").lower()
    if sev not in SEVERITIES:
        rep.err(where, f"severity must be one of {SEVERITIES}, got '{sev}'")
    if f.get("status") not in REPORTABLE_STATUS:
        rep.err(where, f"status must be one of {REPORTABLE_STATUS}, "
                       f"got '{f.get('status')}'")

    # --- cvss ---
    cvss = f.get("cvss") or {}
    score = cvss.get("score")
    if not isinstance(score, (int, float)):
        rep.err(where, "cvss.score is required and must be numeric")
    elif sev in CVSS_BANDS:
        lo, hi = CVSS_BANDS[sev]
        if not (lo <= float(score) <= hi):
            msg = (f"cvss.score {score} is outside the {sev} band "
                   f"({lo}-{hi}); either rescore or restate severity "
                   f"with justification in risk_rationale")
            if f.get("risk_rationale"):
                rep.warn(where, msg + " (downgraded: risk_rationale present)")
            else:
                rep.err(where, msg)
    vector = cvss.get("vector")
    if not vector:
        rep.warn(where, "cvss.vector missing — a bare score is not defensible")
    elif not CVSS_VECTOR_RE.match(vector):
        rep.err(where, f"cvss.vector is malformed: '{vector}'")

    # --- heatmap inputs ---
    if (f.get("likelihood") or "").capitalize() not in ("High", "Medium", "Low"):
        rep.err(where, "likelihood must be High, Medium, or Low")
    if (f.get("impact") or "").capitalize() not in ("Critical", "High", "Medium", "Low"):
        rep.err(where, "impact must be Critical, High, Medium, or Low")

    # --- validation gate ---
    v = f.get("validation")
    if not isinstance(v, dict):
        rep.err(where, "validation object missing — finding cannot be reported")
        return

    for field in REQUIRED_VALIDATION:
        if not v.get(field):
            rep.err(where, f"validation.{field} is required (Phase 13 gate)")

    verdict = (v.get("verdict") or "").upper()
    if verdict != "CONFIRMED":
        rep.err(where, f"validation.verdict is '{verdict}' — only CONFIRMED "
                       f"findings belong in findings[]. Move Potential and "
                       f"Informational items to observations[].")

    reps = v.get("reproductions")
    if isinstance(reps, int):
        if reps < 2:
            rep.err(where, f"validation.reproductions={reps} — the gate "
                           f"requires at least 2 independent reproductions")
    elif reps is not None:
        rep.err(where, "validation.reproductions must be an integer")

    if v.get("fresh_session") is not True:
        rep.err(where, "validation.fresh_session must be true — at least one "
                       "reproduction from a clean session is required")

    if v.get("deterministic") is not True and not v.get("success_rate"):
        rep.err(where, "non-deterministic finding must record "
                       "validation.success_rate, or be downgraded to Potential")

    if not v.get("trust_boundary"):
        rep.err(where, "validation.trust_boundary must name the boundary crossed")

    if sev in ("critical", "high") and not v.get("counter_argument"):
        rep.err(where, "Critical/High findings require "
                       "validation.counter_argument (self-adversarial pass)")

    if not v.get("evidence_file"):
        if sev in ("critical", "high"):
            rep.err(where, "validation.evidence_file is required — the "
                    "finding cannot be reproduced without it")
        else:
            rep.warn(where, "validation.evidence_file missing — record "
                     "the path to the captured evidence")

    if not v.get("fp_checks"):
        rep.warn(where, "validation.fp_checks missing — record which "
                 "false-positive checks were applied (Gate 6)")

    # --- content quality ---
    steps = f.get("steps_to_reproduce")
    if isinstance(steps, list) and len(steps) < 2:
        rep.err(where, "steps_to_reproduce needs at least 2 concrete steps")

    poc = f.get("poc") or ""
    if len(poc.strip()) < 40:
        rep.err(where, "poc is too thin to reproduce — include the actual "
                       "request and the observed response")

    rc = f.get("retest_criteria") or ""
    if len(rc.strip()) < 30:
        rep.err(where, "retest_criteria must be a precise, testable statement")

    if not f.get("cwe"):
        rep.warn(where, "no CWE mapping")
    if not f.get("affected_scope"):
        rep.warn(where, "affected_scope missing — state whether sibling "
                        "endpoints share the root cause")
    if not f.get("risk_rationale"):
        rep.warn(where, "risk_rationale missing — justify the assigned severity")
    if not f.get("owasp_top10"):
        rep.warn(where, "owasp_top10 missing — map to OWASP Top 10 category")
    if not f.get("wstg"):
        rep.warn(where, "wstg missing — map to WSTG test ID")
    if not f.get("attack_scenario"):
        rep.warn(where, "attack_scenario missing — describe the realistic "
                        "attack path (rendered in the report)")

    # --- param_location ---
    pl = f.get("param_location")
    if pl and pl.lower() not in VALID_PARAM_LOCATIONS:
        rep.warn(where, f"param_location '{pl}' is not a recognized value — "
                        f"expected one of {sorted(VALID_PARAM_LOCATIONS)}")

    # --- screenshots ---
    shots = f.get("screenshots")
    if isinstance(shots, list):
        for si, s in enumerate(shots):
            spath = s.get("path") if isinstance(s, dict) else s if isinstance(s, str) else None
            if spath:
                ext = Path(spath).suffix.lower()
                if ext and ext not in IMAGE_EXTS:
                    rep.warn(where, f"screenshots[{si}] '{spath}' is not an "
                                    f"image file — use evidence_file for text captures")


def check_chains(data, rep, finding_ids, finding_status):
    for i, chain in enumerate(data.get("attack_chains") or []):
        where = f"attack_chains[{i}] ({chain.get('name', 'unnamed')})"
        steps = chain.get("steps") or []
        if not steps:
            rep.err(where, "chain has no steps")
        for si, s in enumerate(steps):
            ref = s.get("ref")
            if ref and ref not in finding_ids:
                rep.err(where, f"step[{si}] references unknown finding '{ref}'")
            if not s.get("label"):
                rep.warn(where, f"step[{si}] missing 'label'")
            if not s.get("detection"):
                rep.warn(where, f"step[{si}] missing 'detection' — every "
                         "chain step needs a detection entry")
        refs = [s.get("ref") for s in steps if s.get("ref")]
        if chain.get("validated") is True:
            unconfirmed = [r for r in refs
                           if finding_status.get(r) not in
                           ("Confirmed exploited", "Confirmed")]
            if unconfirmed:
                rep.err(where, f"marked validated:true but these links are not "
                               f"confirmed: {unconfirmed}")
        else:
            result = (chain.get("result") or "").lower()
            if result and not any(t in result for t in HEDGE_TERMS):
                rep.warn(where, "chain is not fully validated — the result "
                                "statement should use hedged language "
                                "('could potentially lead to', 'provides a path toward')")


def check_observations(data, rep):
    caveat = "manual validation could not conclusively confirm exploitability"
    for i, o in enumerate(data.get("observations") or []):
        where = f"observations[{i}] ({o.get('title', 'untitled')})"
        if not o.get("title"):
            rep.err(where, "missing 'title' — every observation needs one")
        if not o.get("detail"):
            rep.warn(where, "missing 'detail' — observation should explain "
                     "what was observed")
        verdict = (o.get("verdict") or "").capitalize()
        if verdict not in ("Potential", "Informational", "Hardening"):
            rep.err(where, "verdict must be Potential, Informational, or Hardening")
        if verdict == "Potential":
            caveat_text = (o.get("caveat") or "").lower()
            has_caveat = ("could not" in caveat_text and "confirm" in caveat_text) \
                or caveat in caveat_text
            if not has_caveat:
                rep.err(where, "Potential observations must carry a caveat "
                               "acknowledging unconfirmed exploitability "
                               "(e.g. the standard caveat line)")

    # Remediation roadmap is required for any engagement with findings.
    if data.get("findings") and not data.get("remediation"):
        rep.err("remediation",
                "required when findings exist — prioritised P0/P1/P2/P3 "
                "items with time windows, quick_wins, and long_term "
                "recommendations. The report without it forces the "
                "client's engineers to re-derive priorities.")


def check_coverage(data, rep):
    cov = data.get("coverage") or {}

    # --- top-level key existence ---
    if "attack_chains" not in data:
        rep.err("attack_chains", "key missing — add an empty array [] if "
                "no findings chain")
    if "observations" not in data:
        rep.warn("observations", "key missing — add an empty array [] if "
                 "there are no observations")

    # --- severity count mismatch (SKILL.md says hard-fail) ---
    findings = data.get("findings") or []
    actual = {}
    for f in findings:
        s = (f.get("severity") or "").lower()
        actual[s] = actual.get(s, 0) + 1
    for sev in SEVERITIES:
        key = f"{sev}_count"
        recorded = cov.get(key)
        if recorded is not None and recorded != actual.get(sev, 0):
            rep.err(f"coverage.{key}",
                    f"recorded {recorded} but actual count is "
                    f"{actual.get(sev, 0)} — use --fix to recompute")

    done, total = cov.get("phases_done"), cov.get("phases_total")
    if done is None or total is None:
        rep.err("coverage", "phases_done and phases_total are required")
    else:
        if not (isinstance(done, (int, float)) and isinstance(total, (int, float))):
            rep.err("coverage", "phases_done and phases_total must be numeric")
        elif done < total:
            rep.warn("coverage", f"only {done}/{total} phases completed — the "
                                 f"report must explain the gap in scope.limitations")
        if isinstance(total, int) and total > 12:
            rep.err("coverage.phases_total",
                    f"phases_total is {total} — the report presents exactly "
                    f"12 phases. A value >12 indicates internal numbering "
                    f"leaked into the report data")
        elif isinstance(total, int) and total != 12:
            rep.warn("coverage.phases_total",
                     f"phases_total is {total} — expected 12 (the standard "
                     f"methodology). Verify this is intentional")

    log = data.get("phase_log") or []
    findings = data.get("findings") or []
    fcov_list = data.get("functional_coverage") or []

    # AUDIT-20261008-2 — findings exist but coverage accounting is empty.
    if len(findings) > 0:
        all_pending = all(
            str(p.get("status", "")).strip().lower() in ("", "pending", "in progress")
            for p in log
        ) if log else True
        if (len(log) == 0 or all_pending) and len(fcov_list) == 0:
            rep.err("coverage",
                    f"findings.json has {len(findings)} finding(s) but NO coverage "
                    f"accounting — phase_log is {'empty' if not log else 'all Pending'} "
                    f"and functional_coverage has zero rows. Complete Steps 28-28c "
                    f"before building the report.")
        if isinstance(done, int) and done == 0 and len(findings) > 0:
            rep.err("coverage.phases_done",
                    f"phases_done is 0 but {len(findings)} finding(s) exist — "
                    f"at least some phases must have been completed to produce "
                    f"findings. Update the coverage record.")

    if len(log) > 12:
        rep.err("phase_log", f"{len(log)} entries — the report presents "
                             f"exactly 12 phases. Use --fix to merge a 13-entry "
                             f"log, or restructure manually")
    elif 0 < len(log) < 12:
        rep.warn("phase_log", f"{len(log)} entries — all 12 reported phases "
                              f"should have a recorded decision")
    for i, p in enumerate(log):
        if not p.get("status"):
            rep.err(f"phase_log[{i}]", "each phase needs an explicit status")
        name = (p.get("name") or "").lower()
        if name and not any(kw in name for kw in PHASE_KEYWORDS):
            rep.warn(f"phase_log[{i}]",
                     f"name '{p.get('name')}' does not match any report-spec "
                     f"phase label keyword — verify it aligns with the 12 "
                     f"standard phases in report-spec.md")

    if not data.get("functional_coverage"):
        rep.err("functional_coverage", "required — every meaningful application "
                                       "function needs an explicit decision")
    valid = {"Tested", "Not Vulnerable", "Finding Identified", "Not Applicable",
             "Not Accessible", "Requires Credentials", "Out of Scope",
             "Blocked / Requires Access"}
    for i, fc in enumerate(data.get("functional_coverage") or []):
        if fc.get("decision") not in valid:
            rep.err(f"functional_coverage[{i}] ({fc.get('function')})",
                    f"decision '{fc.get('decision')}' is not one of {sorted(valid)}")

    if not data.get("positive_findings"):
        rep.err("positive_findings", "no controls recorded as working — a "
                                     "credible report names what was done right")

    # ---- surface-accounting warnings (all advisory, never blocking) ----------
    # Each of these encodes a way a report has previously reached "clean" while a
    # whole area went unexamined. They prompt; they do not obstruct.
    fcov = data.get("functional_coverage") or []
    fn_text = " ".join((r.get("function") or "") + " " + (r.get("note") or "")
                       for r in fcov).lower()

    # AUDIT-20260821-2 — the endpoint inventory (step 11) had no enforcement.
    eps = cov.get("endpoints_enumerated")
    if not isinstance(eps, int) or eps <= 0:
        rep.warn("coverage.endpoints_enumerated",
                 "missing or zero — playbook step 11 requires an endpoint "
                 "inventory before testing. Without a counted surface, every "
                 "downstream 'Not Vulnerable' API decision is unsupported. "
                 "Record the number of endpoints enumerated.")

    # Horizontal authorization must have an explicit decision either way.
    if not re.search(r"horizontal|cross-user|cross-tenant|idor", fn_text):
        rep.warn("functional_coverage",
                 "no horizontal / cross-user authorization row. Record it "
                 "explicitly even when untestable ('Requires Credentials') — "
                 "silence reads as 'checked and clean' to the client.")

    # Network / infrastructure surface. A web-only assessment that never looked
    # below HTTP has previously missed a live hosting control panel.
    if not re.search(r"network|port|infrastructur|control panel|cpanel|hosting",
                     fn_text):
        rep.warn("functional_coverage",
                 "no network / infrastructure exposure row. The application is "
                 "not always the crown jewel — on shared hosting the control "
                 "panel owns the web root, database and mail. Record a decision "
                 "even if it is 'Out of Scope'.")

    # "Not Applicable" is freed budget, not coverage.
    na_phases = [p for p in log
                 if str(p.get("status", "")).strip().lower().startswith("not applicable")]
    if len(na_phases) >= 2:
        limits = " ".join(((data.get("scope") or {}).get("limitations") or [])).lower()
        if not re.search(r"reallocat|redirect|instead spent|budget", limits):
            rep.warn("phase_log",
                     f"{len(na_phases)} phases are Not Applicable but "
                     f"scope.limitations records no reallocation. N/A is freed "
                     f"budget, not coverage — state where that effort went "
                     f"(infrastructure, DNS estate, OSINT, supply chain).")

    # AUDIT-20260929-7 — component/CVE review has no functional_coverage row.
    phase04_done = any(
        "profil" in str(p.get("name", "")).lower() or
        "technology" in str(p.get("name", "")).lower()
        for p in log if str(p.get("status", "")).strip().lower() not in
        ("", "pending", "not started")
    )
    obs = data.get("observations") or []
    has_versioned = any(
        re.search(r"\d+\.\d+", str(o.get("title", "")) + str(o.get("detail", "")))
        for o in obs
    ) or any(
        re.search(r"\d+\.\d+", str(f.get("title", "")) + str(f.get("technical_details", "")))
        for f in data.get("findings") or []
    )
    if phase04_done and has_versioned:
        if not re.search(r"component|cve|known.vuln|outdated|version.review", fn_text):
            rep.warn("functional_coverage",
                     "Phase 04 profiled versioned components but no component / "
                     "known-CVE review row exists in functional_coverage. Record "
                     "whether the mandated step-14d component-version review was "
                     "performed and what it found.")

    # DOCTRINE habit 4 — "Attempt before you declare." A high-value function marked
    # Requires Credentials / Not Accessible is only honest if an access-acquisition
    # attempt is on record (in the row note or scope.limitations). A bare skip here is
    # how the most valuable surface in the engagement goes untested while the report
    # reads as complete.
    HV = re.compile(r"auth|login|session|authoriz|business logic|workflow|"
                    r"\bapi\b|admin|payment|transfer|checkout|onboard|register|registration")
    ATTEMPT = re.compile(r"attempt|tried|register|registration|sign[\s-]?up|oauth|sso|"
                         r"password reset|reset flow|login form|login-form|reconstruct|"
                         r"acquire|acquisition|self[\s-]?regist|otp")
    limits_all = " ".join(((data.get("scope") or {}).get("limitations") or [])).lower()
    skipped_hv = []
    for r in fcov:
        dec = (r.get("decision") or "").strip()
        fn = (r.get("function") or "")
        note = (r.get("note") or "")
        if dec in ("Requires Credentials", "Not Accessible") and HV.search(fn.lower()):
            if not (ATTEMPT.search(note.lower()) or ATTEMPT.search(limits_all)):
                skipped_hv.append(fn)
    if skipped_hv:
        rep.warn("functional_coverage",
                 "high-value function(s) marked Requires Credentials / Not Accessible "
                 "with NO access-acquisition attempt on record: "
                 f"{', '.join(sorted(set(skipped_hv)))}. Doctrine habit 4 — attempt "
                 "before you declare. Record what you tried (registration, OAuth, "
                 "password-reset, login-form testing, JS-reconstructed flow) and why "
                 "it failed, in the row note or scope.limitations. The authenticated "
                 "surface is the one this verdict most often skips unexamined.")


def check_report_sections(data, rep):
    """Validate top-level report sections for required sub-fields."""

    # --- remediation sub-fields ---
    rem = data.get("remediation")
    if isinstance(rem, dict):
        if not rem.get("priorities"):
            rep.warn("remediation", "missing 'priorities' — roadmap needs "
                     "P0-P3 prioritized items with time windows")
        if not rem.get("quick_wins"):
            rep.warn("remediation", "missing 'quick_wins' — actionable items "
                     "the team can fix immediately")
        if not rem.get("long_term"):
            rep.warn("remediation", "missing 'long_term' — strategic "
                     "improvements beyond the quick fixes")

    # --- risk_assessment sub-fields ---
    ra = data.get("risk_assessment")
    if not isinstance(ra, dict):
        rep.err("risk_assessment", "missing — report needs a risk assessment "
                "section with tiers, business_context, systemic_patterns")
    else:
        if not ra.get("tiers"):
            rep.warn("risk_assessment", "missing 'tiers' — categorized risk "
                     "tiers for the executive audience")
        if not ra.get("business_context"):
            rep.warn("risk_assessment", "missing 'business_context' — how the "
                     "findings map to business impact")
        if not ra.get("systemic_patterns"):
            rep.warn("risk_assessment", "missing 'systemic_patterns' — "
                     "patterns that span multiple findings")

    # --- executive_summary ---
    es = data.get("executive_summary")
    if not isinstance(es, dict):
        rep.err("executive_summary", "missing — every report needs an "
                "executive summary")
    else:
        posture = es.get("posture")
        if not posture:
            rep.err("executive_summary", "missing 'posture' — overall "
                    "security posture rating")
        elif isinstance(posture, str) and posture.capitalize() not in (
                "Critical", "High", "Medium", "Low"):
            rep.warn("executive_summary.posture",
                     f"'{posture}' is not a standard rating "
                     f"(Critical/High/Medium/Low)")
        if not es.get("narrative"):
            rep.err("executive_summary", "missing 'narrative' — "
                    "executive-level summary text")

    # --- timeline ---
    tl = data.get("timeline")
    if not tl:
        rep.err("timeline", "missing — include an assessment timeline with "
                "key dates and milestones")
    elif isinstance(tl, list):
        for i, entry in enumerate(tl):
            if isinstance(entry, dict):
                if not entry.get("event"):
                    rep.warn(f"timeline[{i}]", "missing 'event' description")
                if not (entry.get("time") or entry.get("date") or entry.get("day")):
                    rep.warn(f"timeline[{i}]", "missing time/date — each "
                             "timeline entry needs a timestamp")

    # --- role_matrix ---
    rm = data.get("role_matrix")
    if rm is not None:
        rows = []
        if isinstance(rm, dict):
            rows = rm.get("rows") or []
            if not rm.get("roles"):
                rep.warn("role_matrix", "missing 'roles' array")
        elif isinstance(rm, list):
            rows = rm
        for i, r in enumerate(rows):
            if isinstance(r, dict) and not (r.get("role") or r.get("function")):
                rep.warn(f"role_matrix[{i}]", "missing 'role'/'function' — "
                         "each entry needs an identifier")

    # --- assets ---
    assets = data.get("assets")
    if not isinstance(assets, list) or len(assets) == 0:
        rep.err("assets", "required and must be non-empty — list all "
                "discovered hosts and technologies")
    else:
        for i, a in enumerate(assets):
            if not (a.get("host") or a.get("name")):
                rep.err(f"assets[{i}]", "missing 'host' or 'name' — each "
                        "asset needs an identifier")
            if not a.get("kind"):
                rep.warn(f"assets[{i}]", "missing 'kind' — each asset should "
                         "have a kind (hostname, endpoint, technology, etc.)")


def check_disclosure(data, rep):
    d = data.get("disclosure") or {}
    if not d.get("authorization_statement"):
        rep.err("disclosure.authorization_statement",
                "required — the report must state under whose authorization "
                "the assessment was performed")
    if d.get("modified_accounts") and not d.get("artifacts_to_revoke"):
        rep.err("disclosure.artifacts_to_revoke",
                "accounts were modified but no cleanup artifacts are listed")


def autofix(data):
    """Repair only what is MECHANICALLY DERIVABLE from data already present.

    The pipeline should not stop for a gap it can close from its own contents.
    But the line here is hard and deliberate: this function may recompute,
    count and cross-reference. It may NEVER invent a security conclusion —
    no coverage decisions, no limitations text, no scope patterns, no
    findings, no verdicts. Those are claims about testing that was or was not
    performed, and a script cannot know. Anything in that class is reported as
    a DIRECTIVE for the operator to act on, never silently written.

    Returns a list of human-readable descriptions of what it changed.
    """
    fixed = []
    findings = data.get("findings") or []
    cov = data.setdefault("coverage", {})

    # 1. Severity counts must agree with the finding set.
    counts = {}
    for f in findings:
        s = (f.get("severity") or "").lower()
        counts[s] = counts.get(s, 0) + 1
    for sev in ("critical", "high", "medium", "low"):
        key = f"{sev}_count"
        if cov.get(key) != counts.get(sev, 0) and key in cov:
            cov[key] = counts.get(sev, 0)
            fixed.append(f"coverage.{key} recomputed from findings -> {counts.get(sev, 0)}")

    # 2. hosts_tested derivable from the asset list.
    hostnames = [a for a in data.get("assets", []) if a.get("kind") == "hostname"]
    if hostnames and not isinstance(cov.get("hosts_tested"), int):
        cov["hosts_tested"] = len(hostnames)
        fixed.append(f"coverage.hosts_tested set from assets -> {len(hostnames)}")

    # 3. phases_done derivable from the phase log.
    log = data.get("phase_log") or []
    done = sum(1 for p in log
               if str(p.get("status", "")).strip().lower().startswith(("completed", "partial")))
    if log and not isinstance(cov.get("phases_done"), int):
        cov["phases_done"] = done
        fixed.append(f"coverage.phases_done counted from phase_log -> {done}")
    if log and not isinstance(cov.get("phases_total"), int):
        cov["phases_total"] = len(log)
        fixed.append(f"coverage.phases_total set from phase_log -> {len(log)}")

    # 4. Every Critical/High must appear in at_a_glance. The title already
    #    exists, so listing it is a cross-reference, not a new claim.
    es = data.setdefault("executive_summary", {})
    glance = es.setdefault("at_a_glance", [])
    listed = {g.get("id") for g in glance if isinstance(g, dict)}
    for f in findings:
        if (f.get("severity") or "").lower() in ("critical", "high") \
                and f.get("id") not in listed:
            glance.append({"id": f["id"], "text": f.get("title", "")})
            fixed.append(f"executive_summary.at_a_glance += {f['id']} "
                         f"(was missing; text is the finding's own title — review it)")

    # 5. findings[].chains_with must be symmetric.
    by_id = {f.get("id"): f for f in findings}
    for f in findings:
        for other in list(f.get("chains_with") or []):
            o = by_id.get(other)
            if o is not None and f["id"] not in (o.get("chains_with") or []):
                o.setdefault("chains_with", []).append(f["id"])
                fixed.append(f"{other}.chains_with += {f['id']} (chain link was one-way)")

    # 6. Observation verdicts: strip common suffixes that are not valid values.
    #    "Informational — DevSecOps" -> "Informational" (move tag to detail).
    VALID_VERDICTS = {"Potential", "Informational", "Hardening"}
    SUFFIX_RE = re.compile(r"^(Potential|Informational|Hardening)\s*[-—]\s*(.+)$", re.I)
    for i, o in enumerate(data.get("observations") or []):
        v = o.get("verdict", "")
        m = SUFFIX_RE.match(v)
        if m and v not in VALID_VERDICTS:
            base = m.group(1).capitalize()
            tag = m.group(2).strip()
            o["verdict"] = base
            detail = o.get("detail", "")
            if tag.lower() not in detail.lower():
                o["detail"] = f"[{tag}] {detail}"
            fixed.append(f"observations[{i}].verdict '{v}' -> '{base}' "
                         f"(tag '{tag}' moved to detail)")

    # 7. Phase log: if it has exactly 13 entries and entry 12/13 look like the
    #    completeness gate / reporting split, merge them into 12 report-spec phases.
    log = data.get("phase_log") or []
    if len(log) == 13:
        # Check if this is the 13-phase internal numbering that needs folding
        last_name = (log[12].get("name") or "").lower()
        prev_name = (log[11].get("name") or "").lower()
        if ("reporting" in last_name or "validation" in last_name) and \
           ("completeness" in prev_name or "coverage" in prev_name):
            # Merge 12 (completeness gate) note into 13 (reporting) and drop 12
            merged_note = (log[12].get("note") or "")
            gate_note = (log[11].get("note") or "")
            if gate_note:
                merged_note = f"{merged_note} Coverage gate: {gate_note}"
            log[12]["note"] = merged_note
            log[12]["phase"] = 12
            del log[11]
            # Renumber remaining
            for idx, p in enumerate(log):
                p["phase"] = idx + 1
            fixed.append("phase_log: merged 13-entry internal numbering to "
                         "12 report-spec phases (folded completeness gate into "
                         "Reporting & Validation)")
            # Also fix coverage counts
            cov.setdefault("phases_done", 12)
            cov.setdefault("phases_total", 12)
            if cov.get("phases_total") == 13:
                cov["phases_total"] = 12
                fixed.append("coverage.phases_total: 13 -> 12 (report-spec)")
            if isinstance(cov.get("phases_done"), int) and cov["phases_done"] == 13:
                cov["phases_done"] = 12
                fixed.append("coverage.phases_done: 13 -> 12 (report-spec)")

    # 8. Finding ID abbreviation expansion: MED-001 -> MEDIUM-001, etc.
    for f in findings:
        fid = f.get("id", "")
        m = ABBREV_RE.match(fid)
        if m:
            full = ABBREV_MAP.get(m.group(1).upper(), m.group(1).upper())
            new_id = f"{full}-{m.group(2)}"
            f["id"] = new_id
            fixed.append(f"finding id '{fid}' -> '{new_id}' (expanded abbreviation)")

    return fixed


def main():
    ap = argparse.ArgumentParser(description="Phase 13 verification gate")
    ap.add_argument("findings", help="path to findings.json")
    ap.add_argument("--strict", action="store_true",
                    help="treat warnings as blocking")
    ap.add_argument("--fix", action="store_true",
                    help="auto-repair mechanically derivable gaps (counts, "
                         "cross-references, symmetry) in place, then validate. "
                         "Never invents coverage decisions, limitations or findings.")
    args = ap.parse_args()

    path = Path(args.findings)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        print(f"ERROR: no such file: {path}", file=sys.stderr)
        return 2
    except json.JSONDecodeError as e:
        print(f"ERROR: {path} is not valid JSON — {e}", file=sys.stderr)
        return 2

    if args.fix:
        changes = autofix(data)
        if changes:
            path.write_text(json.dumps(data, indent=2, ensure_ascii=False),
                            encoding="utf-8")
            print("=" * 68)
            print(f"  AUTO-FIX — {len(changes)} mechanically derivable gap(s) closed")
            print("=" * 68)
            for c in changes:
                print(f"    [fixed] {c}")
            print()
            print("  Anything still reported below needs a DECISION or more TESTING;")
            print("  it is not derivable from the data and was deliberately not written.")
            print()
        else:
            print("  AUTO-FIX: nothing mechanically derivable to repair.\n")

    rep = Report()

    check_engagement(data, rep)
    check_secrets(data, rep)

    findings = data.get("findings")
    if not isinstance(findings, list):
        rep.err("findings", "must be an array (may be empty)")
        findings = []

    seen_ids = set()
    for i, f in enumerate(findings):
        check_finding(f, i, rep, seen_ids)

    finding_ids = {f.get("id") for f in findings}
    finding_status = {f.get("id"): f.get("status") for f in findings}

    check_chains(data, rep, finding_ids, finding_status)
    check_observations(data, rep)
    check_coverage(data, rep)
    check_report_sections(data, rep)
    check_disclosure(data, rep)

    # cross-reference chains_with
    for f in findings:
        for ref in f.get("chains_with") or []:
            if ref not in finding_ids:
                rep.err(f"findings ({f.get('id')})",
                        f"chains_with references unknown finding '{ref}'")

    # AUDIT-20260821-1: summary sections must not reference findings that do not
    # exist, and must not silently drop a finding after a late-add renumber.
    # This is the gap that once passed a self-contradictory report: the exec
    # summary referenced a phantom LOW-001 and omitted a real High.
    id_re = re.compile(r"\b(?:CRITICAL|HIGH|MEDIUM|LOW)-\d{3}\b")

    def scan_ids(node):
        out = set()
        if isinstance(node, str):
            out.update(m.group(0) for m in id_re.finditer(node))
        elif isinstance(node, dict):
            for v in node.values():
                out |= scan_ids(v)
        elif isinstance(node, list):
            for v in node:
                out |= scan_ids(v)
        return out

    for section in ("executive_summary", "risk_assessment", "timeline",
                    "remediation", "functional_coverage", "attack_chains"):
        for ref in scan_ids(data.get(section)):
            if ref not in finding_ids:
                rep.err(f"{section}",
                        f"references finding '{ref}' which does not exist — a "
                        f"phantom id, usually left by a late-add renumber that "
                        f"did not update this section")

    # Every finding rated High or above should appear in the at-a-glance list,
    # or an executive reader sees a different severity picture than the summary.
    glance_ids = scan_ids(data.get("executive_summary", {}).get("at_a_glance"))
    for f in findings:
        if (f.get("severity") or "").lower() in ("critical", "high") \
                and f.get("id") not in glance_ids:
            rep.err("executive_summary.at_a_glance",
                    f"{f.get('id')} is {f.get('severity')} but is absent from "
                    f"at-a-glance — use --fix or add it manually")

    # Every finding's evidence_file should point at a path that exists relative
    # to the findings file, so a reviewer opening the folder finds the capture.
    base = path.parent
    for f in findings:
        ef = (f.get("validation") or {}).get("evidence_file", "")
        first = ef.split(",")[0].strip().split(" ")[0] if ef else ""
        if first and not (base / first).exists():
            sev = (f.get("severity") or "").lower()
            msg = (f"evidence_file '{first}' does not exist in the engagement "
                   f"directory — the finding cannot be reproduced from the folder")
            if sev in ("critical", "high"):
                rep.err(f"findings ({f.get('id')})", msg)
            else:
                rep.warn(f"findings ({f.get('id')})", msg)

        # Screenshots path existence check
        shots = f.get("screenshots")
        if isinstance(shots, list):
            for s in shots:
                sp = s.get("path") if isinstance(s, dict) else s if isinstance(s, str) else None
                if sp and not (base / sp).exists():
                    rep.warn(f"findings ({f.get('id')})",
                             f"screenshot '{sp}' does not exist — report will "
                             f"show a missing-image placeholder")

    # AUDIT-20260929-8 — report HTML older than findings.json is a stale deliverable.
    report_dir = base / "report"
    if report_dir.is_dir():
        fj_mtime = path.stat().st_mtime
        for html in report_dir.glob("*.html"):
            if html.stat().st_mtime < fj_mtime:
                rep.err(f"report/{html.name}",
                        f"report HTML is older than findings.json "
                        f"(report: {time.strftime('%H:%M', time.localtime(html.stat().st_mtime))}, "
                        f"findings: {time.strftime('%H:%M', time.localtime(fj_mtime))}) "
                        f"— rebuild before delivery")

    # AUDIT-20260929-9 — on small all-Low reports, every finding should be in at_a_glance.
    if not any((f.get("severity") or "").lower() in ("critical", "high") for f in findings):
        if 0 < len(findings) <= 8:
            all_ids = {f.get("id") for f in findings}
            missing = all_ids - glance_ids
            if missing:
                rep.warn("executive_summary.at_a_glance",
                         f"all-Low/Medium report with ≤8 findings but at_a_glance "
                         f"omits: {', '.join(sorted(missing))}. On a small report "
                         f"the executive glance IS the finding list.")

    # AUDIT-20260929-6 + AUDIT-20261008-5 — solo engagement detector.
    state_md = base / "STATE.md"
    ej = data.get("engagement") or data.get("metadata") or {}
    solo_just = ej.get("solo_justification") or ""
    if state_md.is_file() and not solo_just:
        state_text = state_md.read_text(encoding="utf-8", errors="replace")
        actors = set()
        for m in re.finditer(r"(?:^|\n)\s*(?:AGENT|Actor|Lane)\b[:\s]+(\S+)", state_text):
            actors.add(m.group(1).lower())
        if len(actors) <= 1:
            rep.warn("team",
                     f"STATE.md shows {'1 actor (' + next(iter(actors)) + ')' if actors else 'no AGENT/Actor/Lane lines'} "
                     f"— 'run as a company' is the default (SKILL.md step 0). Record "
                     f"a solo_justification in engagement.json or stand up the team.")

    # AUDIT-20261008-5 — Critical/High independent reproduction is enforced
    # via validation.reproductions >= 2 AND validation.fresh_session == true
    # (checked in check_finding, lines 255-265). No additional field needed.

    # severity counts
    counts = {s: sum(1 for f in findings
                     if (f.get("severity") or "").lower() == s)
              for s in SEVERITIES}

    print("=" * 68)
    print("  PHASE 13 VERIFICATION GATE")
    print("=" * 68)
    print(f"  File     : {path}")
    print(f"  Findings : {len(findings)}  "
          f"(C:{counts['critical']} H:{counts['high']} "
          f"M:{counts['medium']} L:{counts['low']})")
    print(f"  Potential/Info observations : {len(data.get('observations') or [])}")
    print(f"  Attack chains               : {len(data.get('attack_chains') or [])}")
    print("-" * 68)

    if rep.errors:
        print(f"\n  BLOCKING VIOLATIONS ({len(rep.errors)}):\n")
        for e in rep.errors:
            print(f"    [X] {e}")

    if rep.warnings:
        print(f"\n  WARNINGS ({len(rep.warnings)}):\n")
        for w in rep.warnings:
            print(f"    [!] {w}")

    print()
    print("-" * 68)
    if rep.errors:
        print("  RESULT: FAILED — fix every blocking violation before "
              "building the report.")
        print("=" * 68)
        return 1
    if args.strict and rep.warnings:
        print("  RESULT: FAILED (--strict) — warnings treated as blocking.")
        print("=" * 68)
        return 1
    print(f"  RESULT: PASSED — {len(rep.warnings)} warning(s), "
          f"0 blocking violations.")
    print("=" * 68)
    return 0


if __name__ == "__main__":
    sys.exit(main())
