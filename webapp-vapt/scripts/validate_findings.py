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
import hashlib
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

    # --- GAP 1: state-change verification for write/mutation findings ---
    desc_lower = (f.get("description") or "").lower()
    title_lower = (f.get("title") or "").lower()
    state_change_keywords = ("state change", "deactivat", "modif", "escalat",
                             "role change", "mass assign", "privilege", "delet",
                             "updat", "write", "mutation")
    is_state_change = any(kw in desc_lower or kw in title_lower
                          for kw in state_change_keywords)
    if is_state_change:
        scv = v.get("state_change_verified")
        if scv is None:
            rep.err(where, "write/mutation finding must set "
                    "validation.state_change_verified (true/false)")
        elif scv is True:
            if not v.get("state_before_evidence"):
                rep.err(where, "state_change_verified=true but "
                        "state_before_evidence is empty — cite the "
                        "evidence file showing the before-state")
            if not v.get("state_after_evidence"):
                rep.err(where, "state_change_verified=true but "
                        "state_after_evidence is empty — cite the "
                        "evidence file showing the after-state")
        elif scv is False:
            adv_verdict = (v.get("adversary_verdict") or "").upper()
            if adv_verdict == "NEEDS-EVIDENCE":
                rep.warn(where, "state_change_verified=false but adversary "
                         "verdict is NEEDS-EVIDENCE — finding ships with "
                         "caveat. Re-test recommended for next engagement")
            else:
                rep.err(where, "state_change_verified=false — a write/mutation "
                        "finding without demonstrated before/after state cannot "
                        "ship. Re-test or downgrade to NEEDS-EVIDENCE")

    # --- GAP 7: candidate_id traceability ---
    if not f.get("candidate_id"):
        rep.warn(where, "candidate_id missing — every finding must trace "
                 "to a CAND-NNN in candidates.json")

    # --- GAP 2: IDOR cross-account control matrix ---
    is_idor = any(kw in desc_lower or kw in title_lower
                  for kw in ("idor", "insecure direct object",
                             "broken access control", "unauthorized access"))
    if is_idor:
        ct = (v.get("control_test") or "").lower()
        if not any(kw in ct for kw in ("matrix", "cross-account", "cross-user",
                                       "two user", "2x2", "own-user", "other-user")):
            rep.warn(where, "IDOR finding should have a cross-account control "
                     "matrix (2x2 minimum) in validation.control_test")

    # --- content quality ---
    steps = f.get("steps_to_reproduce")
    if isinstance(steps, list) and len(steps) < 2:
        rep.err(where, "steps_to_reproduce needs at least 2 concrete steps")

    poc = f.get("poc") or ""
    if len(poc.strip()) < 40:
        rep.err(where, "poc is too thin to reproduce — include the actual "
                       "request and the observed response")
    else:
        if re.search(
                r"https?://[a-zA-Z0-9._-]+\.[a-z]{2,}[A-Z]", poc):
            rep.warn(where, "poc contains a malformed URL (hostname concatenated "
                            "with method/text without a path separator) — not "
                            "reproducible as written")
        # Check for actual HTTP content vs narration/summaries
        has_http_method = bool(re.search(
            r"^(GET|POST|PUT|PATCH|DELETE|OPTIONS|HEAD)\s+/", poc, re.MULTILINE))
        has_http_response = bool(re.search(
            r"^HTTP/[12]\.[012]\s+\d{3}", poc, re.MULTILINE))
        if not has_http_method and not has_http_response:
            rep.warn(where,
                     "poc appears to be a summary/narration — must contain "
                     "the ACTUAL HTTP request (e.g. 'POST /api/...') and "
                     "response (e.g. 'HTTP/1.1 200 OK'). See PoC format rule "
                     "in SKILL.md")

    rc = f.get("retest_criteria") or ""
    if len(rc.strip()) < 30:
        rep.err(where, "retest_criteria must be a precise, testable statement")

    if not f.get("cwe"):
        rep.warn(where, "no CWE mapping")
    if not f.get("affected_scope"):
        rep.warn(where, "affected_scope missing — state whether sibling "
                        "endpoints share the root cause")
    if not f.get("risk_rationale"):
        if sev in ("critical", "high", "medium"):
            rep.err(where, "risk_rationale REQUIRED for Critical/High/Medium — "
                           "justify the assigned severity band")
        else:
            rep.warn(where, "risk_rationale missing — justify the assigned severity")
    if not f.get("owasp_top10"):
        rep.warn(where, "owasp_top10 missing — map to OWASP Top 10 category")
    if not f.get("wstg"):
        rep.warn(where, "wstg missing — map to WSTG test ID")
    if not f.get("attack_scenario"):
        if sev in ("critical", "high", "medium"):
            rep.err(where, "attack_scenario REQUIRED for Critical/High/Medium — "
                           "describe the realistic attack path (rendered in report)")
        else:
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


def check_manifest(rep, base):
    """Verify evidence chain integrity via MANIFEST.sha256."""
    manifest = base / "evidence" / "MANIFEST.sha256"
    if not manifest.is_file():
        evidence_dir = base / "evidence"
        if evidence_dir.is_dir() and any(evidence_dir.iterdir()):
            rep.warn("evidence/MANIFEST.sha256",
                     "manifest not found but evidence files exist — "
                     "evidence chain has no tamper detection. "
                     "Re-capture or generate manifest for existing files.")
        return

    mismatches = []
    missing = []
    verified = 0
    try:
        for line in manifest.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line:
                continue
            parts = line.split("  ", 3)
            if len(parts) < 2:
                continue
            expected_hash, filename = parts[0], parts[1]
            filepath = base / "evidence" / filename
            if not filepath.is_file():
                missing.append(filename)
                continue
            actual_hash = hashlib.sha256(filepath.read_bytes()).hexdigest()
            if actual_hash != expected_hash:
                mismatches.append(filename)
            else:
                verified += 1
    except OSError:
        rep.warn("evidence/MANIFEST.sha256", "could not read manifest file")
        return

    if mismatches:
        rep.err("evidence/MANIFEST.sha256",
                f"HASH MISMATCH — {len(mismatches)} evidence file(s) modified "
                f"after capture: {', '.join(mismatches)}. Evidence chain is "
                f"broken. Investigate before proceeding.")
    if missing:
        rep.warn("evidence/MANIFEST.sha256",
                 f"{len(missing)} file(s) in manifest not found on disk: "
                 f"{', '.join(missing)}")
    if verified > 0 and not mismatches:
        print(f"  MANIFEST: {verified} evidence file(s) verified, "
              f"chain intact.")


def check_process_artifacts(data, rep, base):
    """Validate process artifacts beyond findings.json.

    These checks enforce the skill's process mandates that were previously
    documentation-only. Without them, an operator can skip testing ledger,
    candidates pipeline, coverage challenge, browser.py on SPAs, etc. and
    the validator still passes.
    """

    # --- Evidence chain cryptographic integrity ---
    check_manifest(rep, base)

    # --- GAP 1: candidates.json validation ---
    cand_path = base / "candidates.json"
    if cand_path.is_file():
        try:
            cand = json.loads(cand_path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError):
            cand = None
        if isinstance(cand, dict):
            dismissed = cand.get("dismissed") or []
            candidates = cand.get("candidates") or []
            findings_count = len(data.get("findings") or [])
            if findings_count > 3 and len(dismissed) == 0:
                rep.err("candidates.json",
                        "dismissed array is empty despite "
                        f"{findings_count} findings — negative test results "
                        "(SSRF not vuln, SQLi not vuln, etc.) must be logged "
                        "as dismissed candidates so 'Not Vulnerable' is "
                        "auditable. An empty dismissed array means the "
                        "auditor cannot verify what was tested and found clean.")
            elif 0 < len(dismissed) < 5 and findings_count > 3:
                rep.warn("candidates.json",
                         f"only {len(dismissed)} dismissed candidates for "
                         f"{findings_count} findings — expected at least "
                         f"SQLi, XSS, SSTI, CSRF, CORS, path traversal, "
                         f"command injection to be logged as negative results")
            # Validate dismissed entry structure
            for di, d in enumerate(dismissed):
                dw = f"candidates.json dismissed[{di}]"
                if not d.get("id"):
                    rep.warn(dw, "missing id (expected DISMISSED-NNN)")
                if not d.get("reason"):
                    rep.err(dw, "missing reason — dismissed entry must explain "
                                "what was tested and why it's not vulnerable")
            untriaged = [c for c in candidates
                         if not c.get("disposition") and not c.get("triage")]
            if untriaged:
                rep.err("candidates.json",
                        f"{len(untriaged)} candidate(s) have no triage "
                        f"decision (disposition/triage field). Stage D3 gate "
                        f"question 5 requires every candidate to be triaged.")
    elif (data.get("findings") or []):
        rep.warn("candidates.json",
                 "file not found in engagement directory — the candidate "
                 "pipeline is unauditable without it")

    # --- GAP 2 + 3 + 11 + 13: STATE.md process checks ---
    state_path = base / "STATE.md"
    if state_path.is_file():
        try:
            state_text = state_path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            state_text = ""

        # Testing Ledger completeness
        ledger_match = re.findall(
            r"^\|[^|]+\|[^|]+\|[^|]+\|[^|]+\|",
            state_text, re.MULTILINE)
        ledger_rows = max(0, len(ledger_match) - 1)  # subtract header
        ep_count = (data.get("coverage") or {}).get("endpoints_enumerated", 0)
        if isinstance(ep_count, int) and ep_count > 10 and ledger_rows < ep_count * 0.3:
            rep.err("STATE.md (TESTING LEDGER)",
                    f"only {ledger_rows} testing ledger rows for "
                    f"{ep_count} enumerated endpoints. The ledger is the "
                    f"ONLY artifact proving testing happened. Stage D3 gate "
                    f"requires parameter coverage >= 80%.")

        # Anomalies ledger resolution (AUDIT-20261105-4: upgraded to BLOCKING)
        if re.search(r"ANOMAL", state_text, re.I):
            ano_section = state_text[state_text.lower().find("anomal"):]
            ano_entries = re.findall(r"###\s+(ANO-\d+)", ano_section)
            unresolved = []
            for ano_id in ano_entries:
                # Find the block for this anomaly (stop at next ### or ##)
                pattern = re.compile(
                    rf"###\s+{re.escape(ano_id)}.*?(?=###\s|##\s[^#]|\Z)",
                    re.DOTALL)
                m = pattern.search(ano_section)
                if m:
                    block = m.group(0).lower()
                    # Must match actual resolution, not "unresolved"
                    is_resolved = bool(re.search(
                        r"(?<![un])resolved|(?:^|\W)closed(?:\W|$)|"
                        r"disproved|false.positive|"
                        r"could not resolve because|"
                        r"promoted to .+(?:CRITICAL|HIGH|MEDIUM|LOW)-\d{3}",
                        block))
                    if not is_resolved:
                        unresolved.append(ano_id)
            if unresolved:
                rep.err("STATE.md (ANOMALIES)",
                        f"{len(unresolved)} unresolved anomaly(ies): "
                        f"{', '.join(unresolved)}. D3 gate check 4 — zero "
                        f"open anomalies required before report delivery. "
                        f"Resolve each or mark 'could not resolve because X'.")

        # Coverage Challenge answered
        if "COVERAGE CHALLENGE" in state_text:
            cc_section = state_text[state_text.find("COVERAGE CHALLENGE"):]
            if re.search(r"awaiting|not performed|pending|TBD", cc_section[:300], re.I):
                rep.err("STATE.md (COVERAGE CHALLENGE)",
                        "coverage challenge not completed. D3 gate item 7 — "
                        "name three things NOT tested and justify each. "
                        "Solo engagements must self-administer this.")

        # Checkpoint cognition entries
        cognition_count = len(re.findall(r"CHECKPOINT COGNITION|cognition", state_text, re.I))
        findings_count = len(data.get("findings") or [])
        if findings_count > 5 and cognition_count == 0:
            rep.warn("STATE.md (CHECKPOINT COGNITION)",
                     "no checkpoint cognition entries found. The lead's "
                     "7-question strategic loop must run at EVERY checkpoint.")

        # AUDIT-20261105-9 — TASK GRAPH staleness check
        if re.search(r"TASK GRAPH", state_text):
            done_tasks = len(re.findall(
                r"status\s*=\s*done|status\s*=\s*completed",
                state_text, re.I))
            if done_tasks == 0 and findings_count > 0:
                rep.warn("STATE.md (TASK GRAPH)",
                         "TASK GRAPH has zero tasks marked done/completed "
                         "but findings exist. Coordination trail is "
                         "unreliable — update TASK GRAPH during testing, "
                         "not just at setup.")
        if findings_count > 0:
            tester_logs = len(re.findall(
                r"vapt-tester.*(?:DISPATCHED|completed|done)",
                state_text, re.I))
            if tester_logs == 0:
                rep.warn("STATE.md (AGENT LOG)",
                         "no tester AGENT LOG entries but findings exist. "
                         "Testing trail is reconstructed, not contemporaneous.")

        # Mandatory agent dispatch check
        crit_high = [f for f in (data.get("findings") or [])
                     if (f.get("severity") or "").lower() in ("critical", "high")]
        if crit_high:
            has_reproduction = bool(re.search(r"REPRODUCTION", state_text))
            has_verdicts = bool(re.search(r"VERDICTS?", state_text))
            has_dispatch_log = bool(re.search(
                r"AGENT DISPATCH LOG|vapt-verifier.*DISPATCHED|vapt-adversary.*DISPATCHED",
                state_text, re.I))
            if not has_reproduction and not has_dispatch_log:
                rep.err("STATE.md (AGENT DISPATCH)",
                        f"{len(crit_high)} Critical/High finding(s) but no "
                        f"REPRODUCTION entry and no agent dispatch log. "
                        f"vapt-verifier must independently reproduce every "
                        f"Critical/High before the report. See Mandatory "
                        f"Agent Dispatch Gate in SKILL.md.")
            if not has_verdicts and not has_dispatch_log:
                rep.err("STATE.md (AGENT DISPATCH)",
                        f"{len(crit_high)} Critical/High finding(s) but no "
                        f"VERDICTS entry and no agent dispatch log. "
                        f"vapt-adversary must review every Critical/High "
                        f"before the report. See Mandatory Agent Dispatch "
                        f"Gate in SKILL.md.")
        if findings_count > 0:
            has_pipeline = bool(re.search(
                r"vapt-pipeline.*DISPATCHED|PIPELINE.*CHECK|pipeline.*health",
                state_text, re.I))
            if not has_pipeline:
                rep.warn("STATE.md (AGENT DISPATCH)",
                         "no vapt-pipeline dispatch recorded. Pipeline "
                         "health check should run before the report build.")
            has_chain = bool(re.search(
                r"vapt-chain-researcher.*DISPATCHED|CHAIN.*RESEARCH|attack.chain.*analysis",
                state_text, re.I))
            if not has_chain and findings_count > 2:
                rep.warn("STATE.md (AGENT DISPATCH)",
                         "no vapt-chain-researcher dispatch recorded. "
                         "Chain research identifies multi-finding attack "
                         "paths that individual testing phases miss.")

    elif (data.get("findings") or []):
        rep.warn("STATE.md",
                 "file not found — process artifacts are unverifiable")

    # --- GAP 5: SPA gate — browser.py evidence ---
    tech_text = ""
    for f in (data.get("findings") or []):
        tech_text += " " + (f.get("technical_details") or "")
        tech_text += " " + (f.get("title") or "")
    for o in (data.get("observations") or []):
        tech_text += " " + (o.get("detail") or "")
        tech_text += " " + (o.get("title") or "")
    tech_text = tech_text.lower()
    is_spa = bool(re.search(
        r"next\.?js|react|angular|vue\.?js|nuxt|svelte|spa|single.page.app",
        tech_text))
    if is_spa:
        evidence_dir = base / "evidence"
        browser_evidence = []
        if evidence_dir.is_dir():
            for ef in evidence_dir.iterdir():
                name = ef.name.lower()
                if any(x in name for x in ("domxss", "dom-xss", "crawl",
                                           "render", "browser", "shot")):
                    browser_evidence.append(ef.name)
        if not browser_evidence:
            rep.err("SPA gate (step 18e)",
                    "target is a SPA (React/Angular/Vue/Next.js detected) but "
                    "ZERO browser.py evidence files found in evidence/. "
                    "DOM-based XSS, runtime endpoint observation, and SPA "
                    "crawl are non-negotiable on SPAs. Run browser.py domxss, "
                    "crawl, and render before building the report.")

    # --- GAP 7: Auth header discovery gate ---
    eng = data.get("engagement") or {}
    tech = eng.get("technology") or eng.get("credentials") or {}
    has_auth_findings = any(
        (f.get("severity") or "").lower() in ("critical", "high", "medium")
        and re.search(r"auth|session|token|jwt|cookie", (f.get("title") or "").lower())
        for f in (data.get("findings") or []))
    if has_auth_findings or any(
            fc.get("decision") == "Tested" for fc in (data.get("functional_coverage") or [])
            if "auth" in (fc.get("function") or "").lower()):
        auth_mech = tech.get("auth_mechanism") or tech.get("auth_header") or ""
        if not auth_mech and not isinstance(tech, str):
            rep.warn("engagement.technology.auth_mechanism",
                     "authenticated testing was performed but auth mechanism "
                     "is not recorded. Step 15a — extract header name, format, "
                     "companions, cookies from proxy traffic BEFORE testing.")

    # --- GAP 6: Client-side encryption harness ---
    has_crypto = bool(re.search(
        r"encrypt|aes|rsa|cipher|crypto|obfuscat|sign.*request|hmac",
        tech_text))
    if has_crypto:
        harness_recorded = bool(re.search(
            r"harness|decrypt|replay.tool|encryption.bypass",
            tech_text))
        if not harness_recorded:
            rep.warn("encryption harness (step 14e)",
                     "client-side encryption detected in findings/observations "
                     "but no encryption harness is documented. Without a "
                     "working harness, every injection and parameter-tampering "
                     "test result is void.")

    # --- GAP 16: N/A budget reallocation (upgrade to BLOCKING) ---
    log = data.get("phase_log") or []
    na_phases = [p for p in log
                 if str(p.get("status", "")).strip().lower().startswith("not applicable")]
    if len(na_phases) >= 2:
        limits = " ".join(((data.get("scope") or {}).get("limitations") or [])).lower()
        if not re.search(r"reallocat|redirect|instead spent|budget", limits):
            rep.err("phase_log (N/A reallocation)",
                    f"{len(na_phases)} phases are Not Applicable but "
                    f"scope.limitations records no reallocation. BLOCKING — "
                    f"N/A is freed budget. Record where that effort went.")

    # --- GAP 17: Solo justification (upgrade to BLOCKING) ---
    if state_path.is_file() and not (eng.get("solo_justification") or ""):
        try:
            st = state_path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            st = ""
        actors = set()
        for m in re.finditer(r"(?:^|\n)\s*(?:AGENT|Actor|Lane)\b[:\s]+(\S+)", st):
            actors.add(m.group(1).lower())
        for m in re.finditer(r"owner=(vapt-[a-z-]+|operator)", st, re.I):
            actors.add(m.group(1).lower())
        for m in re.finditer(r"###\s+\d[^·]*·\s*(vapt-[a-z-]+|operator)\s*·", st):
            actors.add(m.group(1).lower())
        if len(actors) <= 1 and len(data.get("findings") or []) > 5:
            rep.err("team (step 0)",
                    f"solo engagement with {len(data.get('findings') or [])} "
                    f"findings and no solo_justification. 'Run as a company' "
                    f"is the DEFAULT. Record solo_justification in "
                    f"engagement.json or dispatch the full agent team.")

    # --- GAP 8: Mandatory session depth checks ---
    fcov = data.get("functional_coverage") or []
    fn_text = " ".join((r.get("function") or "") + " " + (r.get("note") or "")
                       for r in fcov).lower()
    session_tests = ["fixation", "logout", "concurrent", "token validation"]
    if any("session" in (r.get("function") or "").lower() for r in fcov):
        missing_session = [t for t in session_tests
                           if t not in fn_text]
        if len(missing_session) >= 3:
            rep.warn("functional_coverage (step 16a)",
                     f"session management row exists but {len(missing_session)} "
                     f"of 4 mandatory depth checks not documented: "
                     f"{', '.join(missing_session)}. Each is a recorded "
                     f"decision, not optional.")

    # --- GAP 6 (new): Evidence file existence check ---
    evidence_dir = base / "evidence"
    for f in (data.get("findings") or []):
        v = f.get("validation") or {}
        ef = v.get("evidence_file") or ""
        if ef:
            for ef_part in ef.split(","):
                ef_part = ef_part.strip()
                if ef_part:
                    ef_path = base / ef_part
                    if not ef_path.is_file():
                        rep.warn(f"findings ({f.get('id', '?')})",
                                 f"evidence_file '{ef_part}' not found on disk "
                                 f"— broken evidence chain")
                    elif ef_path.stat().st_size < 100:
                        rep.warn(f"findings ({f.get('id', '?')})",
                                 f"evidence_file '{ef_part}' is under 100 bytes "
                                 f"— likely a stub or failed capture")

    # --- AUDIT-20261105-7: Injection coverage ratio ---
    fcov = data.get("functional_coverage") or []
    injection_fc = [r for r in fcov
                    if re.search(r"inject|input.valid", (r.get("function") or "").lower())]
    if injection_fc:
        inj_decision = (injection_fc[0].get("decision") or "").lower()
        if inj_decision in ("not vulnerable", "tested"):
            cand_path = base / "candidates.json"
            inj_endpoints = set()
            if cand_path.is_file():
                try:
                    cand = json.loads(cand_path.read_text(encoding="utf-8"))
                    for d in (cand.get("dismissed") or []):
                        cls = (d.get("class") or d.get("category") or "").lower()
                        if "inject" in cls or "xss" in cls or "sqli" in cls or "ssti" in cls:
                            ep = d.get("endpoint") or d.get("url") or ""
                            if ep:
                                inj_endpoints.add(ep.split("?")[0])
                except (json.JSONDecodeError, OSError):
                    pass
            cov = data.get("coverage") or {}
            ep_count = cov.get("endpoints_enumerated", 0)
            if isinstance(ep_count, int) and ep_count > 10 and len(inj_endpoints) > 0:
                ratio = len(inj_endpoints) / ep_count
                if ratio < 0.3:
                    rep.warn("functional_coverage (injection ratio)",
                             f"Injection tested on {len(inj_endpoints)} of "
                             f"{ep_count} endpoints ({ratio:.0%}). Step 18c "
                             f"requires a recorded tested-vs-available parameter "
                             f"count. A <30% ratio with a 'Not Vulnerable' "
                             f"verdict is unsupported.")

    # --- AUDIT-20261105-11: engagement.json staleness ---
    eng_path = base / "engagement.json"
    if eng_path.is_file() and (data.get("findings") or []):
        try:
            eng_data = json.loads(eng_path.read_text(encoding="utf-8"))
            eng_cov = eng_data.get("coverage") or {}
            if eng_cov.get("phases_done", -1) == 0:
                rep.warn("engagement.json (staleness)",
                         "engagement.json has coverage.phases_done=0 while "
                         "findings.json has findings. engagement.json is an "
                         "unfilled template — populate it or adopt findings.json "
                         "as the single source of truth for coverage data.")
        except (json.JSONDecodeError, OSError):
            pass

    # --- Report timestamp circular dependency fix (GAP 9) ---
    report_dir = base / "report"
    if report_dir.is_dir():
        report_files = list(report_dir.glob("*.html"))
        if report_files:
            newest_report = max(report_files, key=lambda p: p.stat().st_mtime)
            fj_path = base / "findings.json"
            findings_mtime = fj_path.stat().st_mtime if fj_path.is_file() else 0
            if newest_report.stat().st_mtime < findings_mtime:
                # Only BLOCK if there are OTHER blocking violations too
                if rep.errors:
                    rep.err(f"{newest_report.relative_to(base)}",
                            f"report HTML is older than findings.json "
                            f"(report: {time.strftime('%H:%M', time.localtime(newest_report.stat().st_mtime))}, "
                            f"findings: {time.strftime('%H:%M', time.localtime(findings_mtime))}) "
                            f"— rebuild before delivery")
                else:
                    rep.warn(f"{newest_report.relative_to(base)}",
                             f"report HTML is older than findings.json "
                             f"— rebuild before delivery (downgraded from blocking "
                             f"to avoid circular dependency when this is the only issue)")

    # --- Stale report check (GAP 4) ---
    root_reports = list(base.glob("*.html"))
    if root_reports and report_dir.is_dir():
        for rr in root_reports:
            if rr.name.startswith("IAPP-") or rr.name.startswith("iapp-"):
                rep.warn(f"{rr.name}",
                         "stale report HTML in engagement root directory — "
                         "deliverable should be in report/ only. Remove or move "
                         "this file to avoid sending the wrong version")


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

    base = path.parent
    check_process_artifacts(data, rep, base)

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

    # AUDIT-20261016-1: attack_chains steps[].ref must point at a real finding.
    for chain in (data.get("attack_chains") or []):
        chain_name = chain.get("name") or chain.get("title") or "unnamed"
        for step in (chain.get("steps") or []):
            ref = step.get("ref") or ""
            if ref and ref not in finding_ids:
                rep.err(f"attack_chains ({chain_name})",
                        f"step ref '{ref}' does not match any finding ID — "
                        f"usually a dangling reference from a post-adversary "
                        f"renumber. Check the correction sweep.")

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

    # AUDIT-20260929-8 — report HTML older than findings.json.
    # Moved to check_process_artifacts with GAP 9 circular dependency fix:
    # downgraded from BLOCKING to WARNING when it's the only issue, since the
    # build itself resolves it. The check in check_process_artifacts is authoritative.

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
    # Superseded by check_process_artifacts() GAP 17 which upgrades this to
    # BLOCKING when findings > 5. Kept as comment for audit trail.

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
