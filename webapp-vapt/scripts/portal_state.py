#!/usr/bin/env python
"""Devil Security portal - state collector.

Reads the real skill, agent, proposal, changelog and engagement files and emits
portal-state.json. Everything the portal displays comes from here; nothing is
hardcoded in the page. Re-run this, then republish the artifact, to refresh.

Usage:
    python scripts/portal_state.py [engagement-root ...]
"""
import io
import json
import os
import re
import sys
import time
from datetime import datetime, timezone

SKILL = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AGENTS = os.path.join(os.path.expanduser("~"), ".claude", "agents")


def lines(p):
    try:
        with io.open(p, encoding="utf-8", errors="replace") as f:
            return sum(1 for _ in f)
    except Exception:
        return 0


def mtime(p):
    try:
        return datetime.fromtimestamp(os.path.getmtime(p), timezone.utc)\
                       .strftime("%Y-%m-%d %H:%M UTC")
    except Exception:
        return None


def read(p):
    try:
        return io.open(p, encoding="utf-8", errors="replace").read()
    except Exception:
        return ""


# ---------------------------------------------------------------- skill files
def collect_skill():
    files = []
    for rel in ["SKILL.md", "CHANGELOG.md", "PROPOSALS.md"]:
        p = os.path.join(SKILL, rel)
        if os.path.isfile(p):
            files.append({"path": rel, "lines": lines(p), "updated": mtime(p),
                          "group": "root"})
    for group, sub in (("reference", "references"), ("script", "scripts"),
                       ("asset", "assets")):
        d = os.path.join(SKILL, sub)
        if not os.path.isdir(d):
            continue
        for n in sorted(os.listdir(d)):
            p = os.path.join(d, n)
            if os.path.isfile(p):
                files.append({"path": "%s/%s" % (sub, n), "lines": lines(p),
                              "updated": mtime(p), "group": group})
    return files


# -------------------------------------------------------------------- agents
ROLE = {
 "vapt-lead":       ("Engagement lead", "Owns coherence. Defines lanes, catches contradictions, decides the next action."),
 "vapt-recon":      ("Reconnaissance", "Breadth-first read-only mapping of large scopes. Discovers; never tests."),
 "vapt-verifier":   ("Independent reproduction", "Reproduces each Critical and High from a cold start."),
 "vapt-adversary":  ("Adversarial review", "Tries to disprove findings. Second mode: pre-action veto."),
 "vapt-auditor":    ("Post-engagement audit", "Names the skill gap behind anything found late."),
 "vapt-researcher": ("Continuous research", "Monitors sources for classes the skill would miss."),
 "vapt-developer":  ("Implementation", "Applies cleared proposals to the skill and verifies it still holds."),
}
WRITES = {
 "vapt-lead": "STATUS - LANES - DECISIONS - DIRECTIVES",
 "vapt-recon": "SURFACE",
 "vapt-verifier": "REPRODUCTION (exclusive)",
 "vapt-adversary": "VERDICTS (exclusive)",
 "vapt-auditor": "PROPOSALS.md",
 "vapt-researcher": "PROPOSALS.md",
 "vapt-developer": "the skill files + CHANGELOG.md",
}


def collect_agents():
    out = []
    if not os.path.isdir(AGENTS):
        return out
    for n in sorted(os.listdir(AGENTS)):
        if not (n.startswith("vapt-") and n.endswith(".md")):
            continue
        p = os.path.join(AGENTS, n)
        txt = read(p)
        name = n[:-3]
        m = re.search(r"^tools:\s*(.+)$", txt, re.M)
        mo = re.search(r"^model:\s*(.+)$", txt, re.M)
        role, blurb = ROLE.get(name, ("Agent", ""))
        out.append({
            "name": name, "role": role, "blurb": blurb,
            "tools": (m.group(1).strip() if m else ""),
            "model": (mo.group(1).strip() if mo else ""),
            "lines": lines(p), "defined": mtime(p),
            "writes": WRITES.get(name, ""),
        })
    return out


# ----------------------------------------------------------------- proposals
def collect_proposals():
    txt = read(os.path.join(SKILL, "PROPOSALS.md"))
    items = []
    blocks = re.split(r"\n(?=## \[)", txt)
    for b in blocks:
        m = re.match(r"## \[([A-Z]+-[0-9A-Za-z-]+)\]\s*(.+)", b)
        if not m:
            continue
        sev = re.search(r"\*\*Severity:\*\*\s*(\w+)", b)
        st = re.search(r"\*\*Status:\*\*\s*([A-Z-]+)", b)
        src = re.search(r"\*\*Source:\*\*\s*(.+)", b)
        items.append({
            "id": m.group(1),
            "title": m.group(2).strip()[:150],
            "severity": (sev.group(1) if sev else "Unknown"),
            "status": (st.group(1) if st else "UNKNOWN"),
            "origin": ("researcher" if m.group(1).startswith("RESEARCH")
                       else "auditor" if m.group(1).startswith("AUDIT") else "other"),
            "source": (src.group(1).strip()[:110] if src else ""),
        })
    return items


# ----------------------------------------------------------------- changelog
def collect_changelog():
    txt = read(os.path.join(SKILL, "CHANGELOG.md"))
    rows = []
    for ln in txt.splitlines():
        m = re.match(r"^(\d{4}-\d{2}-\d{2})\s*\|\s*([^|]+)\|\s*([^|]+)\|\s*(.+)$", ln.strip())
        if m:
            rows.append({"date": m.group(1), "area": m.group(2).strip(),
                         "change": m.group(3).strip(), "source": m.group(4).strip(),
                         "auto": "[auto]" in m.group(4)})
    by_date = {}
    for r in rows:
        by_date[r["date"]] = by_date.get(r["date"], 0) + 1
    return {"entries": rows[-14:][::-1], "total": len(rows),
            "auto_applied": sum(1 for r in rows if r["auto"]),
            "by_date": sorted(by_date.items())}


# --------------------------------------------------------------- engagements
def collect_engagements(roots):
    out = []
    for root in roots:
        if not os.path.isdir(root):
            continue
        for n in sorted(os.listdir(root)):
            d = os.path.join(root, n)
            if not (os.path.isdir(d) and n.startswith("vapt-")):
                continue
            st = read(os.path.join(d, "STATE.md"))
            fj = os.path.join(d, "findings.json")
            sev = {"critical": 0, "high": 0, "medium": 0, "low": 0}
            target, status = n[5:], "unknown"
            if os.path.isfile(fj):
                try:
                    data = json.load(io.open(fj, encoding="utf-8"))
                    for f in data.get("findings", []):
                        s = f.get("severity", "").lower()
                        if s in sev:
                            sev[s] += 1
                    target = data.get("engagement", {}).get("target", target)
                    status = data.get("coverage", {}).get("validation_status", "unknown")
                except Exception:
                    pass
            stage = re.search(r"- Stage\s*:\s*(.+)", st)
            nxt = re.search(r"- Next action\s*:\s*(.+)", st)
            rep = os.path.join(d, "report")
            out.append({
                "dir": n, "target": target,
                "stage": (stage.group(1).strip() if stage else "-"),
                "next": (nxt.group(1).strip()[:120] if nxt else "-"),
                "validation": status, "severity": sev,
                "evidence": (len(os.listdir(os.path.join(d, "evidence")))
                             if os.path.isdir(os.path.join(d, "evidence")) else 0),
                "intel": (len(os.listdir(os.path.join(d, "intel")))
                          if os.path.isdir(os.path.join(d, "intel")) else 0),
                "report": (sorted(os.listdir(rep))[0] if os.path.isdir(rep) and os.listdir(rep) else None),
                "updated": mtime(os.path.join(d, "STATE.md")) or mtime(d),
            })
    return out


def main():
    roots = sys.argv[1:] or [os.getcwd()]
    files = collect_skill()
    state = {
        "generated": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
        "generated_epoch": int(time.time()),
        "skill": {
            "files": files,
            "total_lines": sum(f["lines"] for f in files),
            "counts": {g: sum(1 for f in files if f["group"] == g)
                       for g in ("root", "reference", "script", "asset")},
            "last_change": max([f["updated"] for f in files if f["updated"]] or ["-"]),
        },
        "agents": collect_agents(),
        "proposals": collect_proposals(),
        "changelog": collect_changelog(),
        "engagements": collect_engagements(roots),
    }
    out = os.path.join(SKILL, "portal-state.json")
    io.open(out, "w", encoding="utf-8").write(json.dumps(state, indent=1, ensure_ascii=False))
    print("portal-state.json written")
    print("  skill      : %d files, %d lines" % (len(files), state["skill"]["total_lines"]))
    print("  agents     : %d" % len(state["agents"]))
    print("  proposals  : %d" % len(state["proposals"]))
    print("  changelog  : %d entries (%d auto-applied)"
          % (state["changelog"]["total"], state["changelog"]["auto_applied"]))
    print("  engagements: %d" % len(state["engagements"]))


if __name__ == "__main__":
    main()