#!/usr/bin/env python3
"""
Build a self-contained enterprise VAPT report (single HTML file) from findings.json.

Every count, gauge, chart, heatmap cell and badge is derived from the data, so the
report's numbers can never contradict its findings.

Usage:
    python build_report.py <findings.json> [-o out.html] [--skip-gate]

The Phase 13 gate (validate_findings.py) runs first unless --skip-gate is passed.
"""

import argparse
import base64
import html
import json
import subprocess
import sys
from collections import Counter
from pathlib import Path

# Directory that findings.json lives in — screenshot/evidence paths in the data are
# resolved relative to this so they can be embedded into the self-contained report.
BASE_DIR = Path(".")
_IMG_MIME = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
             ".gif": "image/gif", ".webp": "image/webp", ".svg": "image/svg+xml"}


def embed_evidence_files(f):
    """Render a finding's `evidence` field as collapsible blocks with full content.

    Handles both formats:
    - String: rendered as a paragraph (legacy/simple)
    - List of file paths: each file loaded from disk and embedded in a collapsible
      <details> block with copy button. Full content, no truncation.
    """
    ev = f.get("evidence")
    if not ev:
        return ""
    if isinstance(ev, str):
        return f"<p>{e(ev)}</p>"
    if not isinstance(ev, list):
        return f"<p>{e(str(ev))}</p>"
    blocks = []
    for ef in ev:
        if not isinstance(ef, str):
            continue
        p = Path(ef)
        if not p.is_absolute():
            p = BASE_DIR / p
        try:
            raw = p.read_text(encoding="utf-8")
        except Exception:
            blocks.append(
                f'<div style="font-size:12px;color:var(--muted);font-family:\'IBM Plex Mono\','
                f'monospace;padding:3px 0">{e(ef)} (not found)</div>')
            continue
        # Pretty-print JSON if possible
        try:
            parsed = json.loads(raw)
            display = json.dumps(parsed, indent=2, ensure_ascii=False)
        except (json.JSONDecodeError, ValueError):
            display = raw
        blocks.append(
            f'<details style="margin:4px 0;background:var(--cream);border:1px solid var(--stone);'
            f'border-radius:5px">'
            f'<summary style="cursor:pointer;padding:7px 11px;font-size:12.5px;color:var(--navy-mid);'
            f"font-family:'IBM Plex Mono',monospace;font-weight:500\">"
            f'{e(ef)}</summary>'
            f'<div style="padding:0 11px 11px">'
            f'<div class="code-block"><button class="copy-btn" onclick="copyCode(this)">Copy</button>'
            f'<pre><code>{e(display)}</code></pre></div>'
            f'</div></details>')
    return "\n".join(blocks)


def embed_images(f):
    """Render a finding's `screenshots` as inline base64 <img> so a reader SEES the PoC.

    Accepts a list of path strings, or of {path, caption} objects. Paths resolve
    relative to BASE_DIR (the findings.json directory). Missing/oversized files are
    skipped with a visible note rather than breaking the build.
    """
    shots = f.get("screenshots") or []
    if isinstance(shots, str):
        shots = [shots]
    if not shots:
        return ""
    blocks = []
    for item in shots:
        path = item.get("path") if isinstance(item, dict) else item
        caption = item.get("caption", "") if isinstance(item, dict) else ""
        if not path:
            continue
        p = Path(path)
        if not p.is_absolute():
            p = BASE_DIR / p
        try:
            raw = p.read_bytes()
        except Exception:
            blocks.append(f'<p class="shot-missing">[screenshot not found: {e(path)}]</p>')
            continue
        if len(raw) > 6_000_000:  # keep the self-contained file sane
            blocks.append(f'<p class="shot-missing">[screenshot too large to embed: {e(path)}]</p>')
            continue
        mime = _IMG_MIME.get(p.suffix.lower(), "image/png")
        b64 = base64.b64encode(raw).decode("ascii")
        cap = f'<figcaption>{e(caption)}</figcaption>' if caption else ""
        blocks.append(
            f'<figure class="poc-shot">'
            f'<img src="data:{mime};base64,{b64}" alt="{e(caption or path)}" '
            f'style="max-width:100%;border:1px solid #cbd5e0;border-radius:6px;" loading="lazy">'
            f'{cap}</figure>')
    return "".join(blocks)

# Windows consoles default to a legacy code page; force UTF-8 on our own output
# so status messages render correctly. The report file is always written UTF-8.
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

SEVS = ["critical", "high", "medium", "low"]
SEV_LABEL = {"critical": "Critical", "high": "High",
             "medium": "Medium", "low": "Low", "info": "Informational"}
SEV_HEX = {"critical": "#C53030", "high": "#DD6B20",
           "medium": "#D69E2E", "low": "#38A169", "info": "#4A5568"}


def e(x):
    """HTML-escape any scalar."""
    return html.escape(str(x if x is not None else ""), quote=True)


def lines(items):
    # A bare string is a single line, NOT an iterable of characters. Without this
    # guard, a finding that set e.g. "remediation": "Do not ..." (a string instead
    # of a list) rendered as one <li> per character. Treat str/bytes as one item.
    if isinstance(items, (str, bytes)):
        items = [items] if items else []
    return [i for i in (items or []) if i]


def ul(items, cls=""):
    if not items:
        return ""
    c = f' class="{cls}"' if cls else ""
    return f"<ul{c}>" + "".join(f"<li>{e(i)}</li>" for i in lines(items)) + "</ul>"


def ol(items):
    if not items:
        return ""
    return "<ol>" + "".join(f"<li>{e(i)}</li>" for i in lines(items)) + "</ol>"


def paras(items):
    return "".join(f"<p>{e(p)}</p>" for p in lines(items))


# ----------------------------------------------------------------------------
# CSS — Corporate Navy & Gold house style
# ----------------------------------------------------------------------------
CSS = """
@import url('https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:ital,wght@0,300;0,400;0,500;0,600;0,700;1,400&family=IBM+Plex+Mono:wght@400;500;600;700&display=swap');

*,*::before,*::after{box-sizing:border-box;margin:0;padding:0}
html{scroll-behavior:smooth;scroll-padding-top:90px}
:root{
  --navy-deep:#0A2540;--navy-primary:#1B3A5C;--navy-mid:#2C5282;--navy-soft:#4A6FA5;--navy-mist:#B8C9DC;
  --gold-deep:#8B6914;--gold-primary:#B8860B;--gold-bright:#D4AF37;--gold-light:#F5E6C8;--gold-mist:#FAF3E0;
  --ivory:#FAF8F3;--paper:#FFFFFF;--cream:#F5F0E6;--stone:#E8E0D0;--line:#D4C5A0;
  --charcoal:#2D3748;--slate:#4A5568;--muted:#718096;--silver:#A0AEC0;
  --critical:#C53030;--critical-bg:#FED7D7;--critical-border:#9B2C2C;
  --high:#DD6B20;--high-bg:#FEEBC8;--high-border:#C05621;
  --medium:#D69E2E;--medium-bg:#FEF5E7;--medium-border:#B7791F;
  --low:#38A169;--low-bg:#C6F6D5;--low-border:#2F855A;
  --info:#4A5568;--info-bg:#E2E8F0;--info-border:#2D3748;
  --sidebar-w:290px;
}
body{font-family:'IBM Plex Sans',-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;
  font-size:15px;line-height:1.65;color:var(--charcoal);background:var(--ivory);
  -webkit-font-smoothing:antialiased}
code,pre,.mono{font-family:'IBM Plex Mono',ui-monospace,SFMono-Regular,Menlo,Consolas,monospace}
a{color:var(--navy-mid)}

.progress-bar{position:fixed;top:0;left:0;height:3px;width:0;z-index:1000;
  background:linear-gradient(90deg,var(--gold-primary),var(--gold-bright))}

/* ---------- Sidebar ---------- */
.sidebar{position:fixed;top:0;left:0;width:var(--sidebar-w);height:100vh;overflow-y:auto;
  background:var(--navy-deep);color:#E2E8F0;padding:26px 18px;z-index:900;
  border-right:3px solid var(--gold-primary)}
.sidebar-brand h2{font-size:19px;font-weight:700;color:#fff;letter-spacing:-.3px;word-break:break-all}
.sidebar-brand p{font-size:11px;text-transform:uppercase;letter-spacing:1.6px;color:var(--gold-bright);margin-top:2px}
.sidebar-brand .domain{display:inline-block;margin-top:8px;font-size:11px;padding:3px 8px;
  background:rgba(212,175,55,.13);border:1px solid rgba(212,175,55,.35);border-radius:3px;
  color:var(--gold-light);font-family:'IBM Plex Mono',monospace;word-break:break-all}
.search-box{margin:20px 0 14px}
.search-box input{width:100%;padding:9px 11px;background:rgba(255,255,255,.07);
  border:1px solid rgba(255,255,255,.16);border-radius:4px;color:#fff;font-size:13px;
  font-family:inherit}
.search-box input::placeholder{color:#8FA4BC}
.search-box input:focus{outline:none;border-color:var(--gold-bright);background:rgba(255,255,255,.11)}
.severity-filter{display:flex;flex-wrap:wrap;gap:6px;margin-bottom:20px}
.filter-chip{font-size:11px;padding:4px 9px;border-radius:20px;cursor:pointer;
  background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.16);color:#CBD5E0;
  font-family:inherit;transition:.15s}
.filter-chip:hover{background:rgba(255,255,255,.14)}
.filter-chip.active{background:var(--gold-primary);border-color:var(--gold-bright);color:#fff;font-weight:600}
.filter-chip .count{opacity:.8;margin-left:3px}
.toc-section{margin-bottom:16px}
.toc-eyebrow{font-size:9.5px;text-transform:uppercase;letter-spacing:1.5px;color:var(--gold-bright);
  margin-bottom:6px;font-weight:600}
.toc a{display:flex;align-items:center;gap:8px;padding:5px 8px;font-size:12.5px;color:#CBD5E0;
  text-decoration:none;border-radius:4px;transition:.15s}
.toc a:hover{background:rgba(255,255,255,.08);color:#fff}
.toc a.active{background:rgba(212,175,55,.16);color:#fff;font-weight:600}
.toc-sev{width:6px;height:6px;border-radius:50%;flex-shrink:0}
.sidebar-footer{margin-top:26px;padding-top:16px;border-top:1px solid rgba(255,255,255,.12);
  font-size:10.5px;color:#8FA4BC;text-align:center}
.classification-mark{color:var(--gold-bright);font-size:15px;margin-bottom:4px}

/* ---------- Main ---------- */
.main-content{margin-left:var(--sidebar-w);padding:0 44px 80px;max-width:1180px}
section{padding:52px 0;border-bottom:1px solid var(--stone)}
section:last-child{border-bottom:none}
.section-eyebrow{font-size:10.5px;text-transform:uppercase;letter-spacing:2px;
  color:var(--gold-deep);font-weight:600;margin-bottom:6px}
.section-title{font-size:29px;font-weight:700;color:var(--navy-deep);letter-spacing:-.5px;
  position:relative;padding-bottom:12px;margin-bottom:18px}
.section-title::after{content:'';position:absolute;left:0;bottom:0;width:52px;height:3px;
  background:linear-gradient(90deg,var(--gold-primary),var(--gold-bright))}
.subsection-title{font-size:19px;font-weight:600;color:var(--navy-primary);margin:28px 0 12px;
  padding-left:13px;position:relative}
.subsection-title::before{content:'';position:absolute;left:0;top:5px;bottom:5px;width:3px;
  background:var(--gold-primary);border-radius:2px}
.section-sub{color:var(--slate);margin-bottom:22px;max-width:82ch}
h3,h4{color:var(--navy-primary)}
p{margin-bottom:10px}
ul,ol{margin:0 0 10px 20px}
li{margin-bottom:5px}

/* ---------- Cover ---------- */
.cover{margin-left:var(--sidebar-w);background:linear-gradient(150deg,#0A2540 0%,#1B3A5C 55%,#2C5282 100%);
  color:#fff;padding:70px 44px;position:relative;overflow:hidden}
.cover::after{content:'';position:absolute;right:-90px;top:-90px;width:340px;height:340px;
  border-radius:50%;background:radial-gradient(circle,rgba(212,175,55,.20),transparent 68%)}
.cover-eyebrow{font-size:11px;text-transform:uppercase;letter-spacing:3px;color:var(--gold-bright);
  font-weight:600;margin-bottom:16px}
.cover-title{font-size:46px;font-weight:700;line-height:1.12;letter-spacing:-1.2px;margin-bottom:6px}
.cover h2{font-size:26px;font-weight:400;color:var(--gold-light);margin-bottom:20px;word-break:break-all}
.cover-blurb{max-width:78ch;color:#D6E0EC;font-size:15px;margin-bottom:30px}
.cover-badges{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:30px}
.cover-badge{font-size:10.5px;letter-spacing:1.4px;text-transform:uppercase;padding:5px 12px;
  border:1px solid rgba(212,175,55,.5);border-radius:3px;color:var(--gold-light);
  background:rgba(212,175,55,.1);font-weight:600}
.cover-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(165px,1fr));gap:18px;
  padding-top:26px;border-top:1px solid rgba(255,255,255,.18);position:relative;z-index:2}
.cover-item .k{font-size:10px;text-transform:uppercase;letter-spacing:1.5px;color:var(--gold-bright);
  margin-bottom:3px;font-weight:600}
.cover-item .v{font-size:14px;color:#fff}
.cover-foot{margin-top:30px;font-size:11px;color:#93A9C4;letter-spacing:.6px}

/* ---------- Cards / grids ---------- */
.coverage-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(215px,1fr));gap:16px}
.gauge-card{background:var(--paper);border:1px solid var(--stone);border-radius:6px;padding:16px;text-align:center}
.gauge-card h4{font-size:12px;text-transform:uppercase;letter-spacing:1.2px;color:var(--slate);margin-bottom:6px}
.gauge-svg{width:100%;max-width:200px;height:auto}
.gauge-label{font-size:11px;color:var(--muted);margin-top:6px;line-height:1.4}

.methodology-checklist{background:var(--paper);border:1px solid var(--stone);border-left:3px solid var(--gold-primary);
  border-radius:6px;padding:20px}
.methodology-checklist h4{font-size:14px;text-transform:uppercase;letter-spacing:1.2px;margin-bottom:12px}
.checklist{list-style:none;margin:0;columns:2;column-gap:28px}
.checklist li{padding-left:22px;position:relative;font-size:13.5px;margin-bottom:7px;break-inside:avoid}
.checklist li::before{content:'✓';position:absolute;left:0;color:var(--low-border);font-weight:700}
@media(max-width:760px){.checklist{columns:1}}

.surface-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(270px,1fr));gap:14px}
.surface-card{background:var(--paper);border:1px solid var(--stone);border-radius:6px;padding:15px;
  border-top:3px solid var(--navy-mid)}
.surface-card.tech{border-top-color:var(--gold-primary)}
.surface-card h4{font-size:14px;margin-bottom:5px;word-break:break-all;font-family:'IBM Plex Mono',monospace}
.surface-card p{font-size:12.5px;color:var(--slate);margin:0}

.stats-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(185px,1fr));gap:14px}
.stat-card{background:var(--paper);border:1px solid var(--stone);border-radius:6px;padding:20px;
  border-left:4px solid var(--navy-mid)}
.stat-card.stat-critical{border-left-color:var(--critical)}
.stat-card.stat-high{border-left-color:var(--high)}
.stat-card.stat-medium{border-left-color:var(--medium)}
.stat-card.stat-low{border-left-color:var(--low)}
.stat-card.stat-gold{border-left-color:var(--gold-primary)}
.stat-number{font-size:36px;font-weight:800;color:var(--navy-deep);line-height:1}
.stat-label{font-size:11.5px;text-transform:uppercase;letter-spacing:1.2px;color:var(--slate);margin-top:5px}
.stat-trend{font-size:11.5px;color:var(--muted);margin-top:7px}

.risk-badge{display:inline-block;padding:3px 13px;border-radius:3px;font-size:14px;font-weight:700;
  text-transform:uppercase;letter-spacing:1.4px;vertical-align:middle}
.risk-critical{background:var(--critical-bg);color:var(--critical-border);border:1px solid var(--critical)}
.risk-high{background:var(--high-bg);color:var(--high-border);border:1px solid var(--high)}
.risk-medium{background:var(--medium-bg);color:var(--medium-border);border:1px solid var(--medium)}
.risk-low{background:var(--low-bg);color:var(--low-border);border:1px solid var(--low)}

.glance-list{list-style:none;margin-left:0}
.glance-list li{background:var(--paper);border:1px solid var(--stone);border-left:3px solid var(--critical);
  border-radius:4px;padding:10px 14px;margin-bottom:8px;font-size:13.5px}
.glance-list li .gid{font-family:'IBM Plex Mono',monospace;font-weight:700;color:var(--critical-border);
  margin-right:8px;font-size:12px}

.positive-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(290px,1fr));gap:14px}
.positive-card{background:var(--paper);border:1px solid var(--stone);border-left:3px solid var(--low);
  border-radius:6px;padding:15px}
.positive-card h4{font-size:14px;margin-bottom:5px}
.positive-card h4::before{content:'✓ ';color:var(--low-border)}
.positive-card p{font-size:12.5px;color:var(--slate);margin:0}

.callout{background:var(--gold-mist);border:1px solid var(--line);border-left:4px solid var(--gold-primary);
  border-radius:5px;padding:16px 18px;margin:18px 0}
.callout-title{font-weight:700;color:var(--navy-deep);margin-bottom:6px;font-size:14px}
.callout.warn{background:var(--critical-bg);border-color:var(--critical);border-left-color:var(--critical-border)}

/* ---------- Tables ---------- */
table{width:100%;border-collapse:collapse;background:var(--paper);border:1px solid var(--stone);
  border-radius:6px;overflow:hidden;font-size:13.5px;margin-bottom:14px}
thead th{background:var(--navy-deep);color:#fff;text-align:left;padding:10px 13px;font-size:11px;
  text-transform:uppercase;letter-spacing:1.1px;font-weight:600}
tbody td{padding:9px 13px;border-top:1px solid var(--stone);vertical-align:top}
tbody tr:nth-child(even){background:#FCFBF8}
.table-wrap{overflow-x:auto}
td code,p code,li code{background:var(--cream);border:1px solid var(--stone);border-radius:3px;
  padding:1px 5px;font-size:12px;color:var(--navy-primary)}
.pill{display:inline-block;padding:1px 8px;border-radius:11px;font-size:11px;font-weight:600}
.pill-critical{background:var(--critical-bg);color:var(--critical-border)}
.pill-high{background:var(--high-bg);color:var(--high-border)}
.pill-medium{background:var(--medium-bg);color:var(--medium-border)}
.pill-low{background:var(--low-bg);color:var(--low-border)}
.pill-info{background:var(--info-bg);color:var(--info-border)}
.pill-ok{background:var(--low-bg);color:var(--low-border)}
.pill-bad{background:var(--critical-bg);color:var(--critical-border)}
.pill-na{background:var(--info-bg);color:var(--slate)}

/* ---------- Charts ---------- */
.chart-card{background:var(--paper);border:1px solid var(--stone);border-radius:6px;padding:20px;margin-bottom:16px}
.chart-title{font-size:14px;text-transform:uppercase;letter-spacing:1.2px;color:var(--slate);margin-bottom:14px}
.bar-row{display:flex;align-items:center;gap:12px;margin-bottom:10px}
.bar-label{width:96px;flex-shrink:0;font-size:12.5px;font-weight:600}
.bar-track{flex:1;height:22px;background:var(--cream);border-radius:3px;overflow:hidden}
.bar-fill{height:100%;border-radius:3px;display:flex;align-items:center;justify-content:flex-end;
  padding-right:8px;color:#fff;font-size:11.5px;font-weight:700;min-width:26px}

.heatmap{border-collapse:separate;border-spacing:4px;background:none;border:none}
.heatmap th{background:none;color:var(--slate);font-size:10.5px;text-transform:uppercase;
  letter-spacing:1px;padding:6px;text-align:center}
.heatmap td{border:1px solid var(--stone);border-radius:5px;padding:10px 8px;text-align:center;
  min-width:96px;background:var(--paper)}
.heatmap .cell-n{font-size:20px;font-weight:800;line-height:1.1}
.heatmap .cell-ids{font-size:9.5px;font-family:'IBM Plex Mono',monospace;color:var(--slate);
  margin-top:3px;word-break:break-all;line-height:1.3}
.hm-crit{background:var(--critical-bg)!important;border-color:var(--critical)!important}
.hm-high{background:var(--high-bg)!important;border-color:var(--high)!important}
.hm-med{background:var(--medium-bg)!important;border-color:var(--medium)!important}
.hm-low{background:var(--low-bg)!important;border-color:var(--low)!important}
.hm-empty{background:#FBFAF7!important;color:var(--silver)}

/* ---------- Kill chain ---------- */
.chain{background:var(--navy-deep);border-radius:8px;padding:26px;color:#fff;margin-bottom:18px;overflow-x:auto}
.chain-intro{color:#C7D5E4;font-size:13.5px;margin-bottom:20px;max-width:82ch}
.chain-flow{display:flex;align-items:stretch;gap:8px;min-width:min-content}
.chain-step{background:rgba(255,255,255,.07);border:1px solid rgba(212,175,55,.35);border-radius:6px;
  padding:14px;min-width:190px;flex:1}
.chain-step .cs-ref{font-size:9.5px;letter-spacing:1.3px;text-transform:uppercase;color:var(--gold-bright);
  font-weight:700;margin-bottom:6px}
.chain-step .cs-label{font-size:15px;font-weight:700;margin-bottom:6px;line-height:1.25}
.chain-step .cs-endpoint{font-family:'IBM Plex Mono',monospace;font-size:10.5px;color:var(--gold-light);
  word-break:break-all;margin-bottom:6px}
.chain-step ul{list-style:none;margin:0}
.chain-step li{font-size:11.5px;color:#BFD0E2;margin-bottom:2px}
.chain-step li::before{content:'· '}
.chain-step .cs-detect{margin-top:8px;padding:6px 8px;border-left:2px solid #38A169;
  background:rgba(56,161,105,.10);border-radius:0 3px 3px 0}
.chain-step .cs-detect-tag{display:block;font-size:8.5px;letter-spacing:.09em;font-weight:600;
  color:#68D391;margin-bottom:3px}
.chain-step .cs-detect li{color:#A7D7BC}
.chain-arrow{display:flex;flex-direction:column;align-items:center;justify-content:center;
  color:var(--gold-bright);font-size:19px;padding:0 2px;min-width:70px}
.chain-arrow span{font-size:9.5px;color:#93A9C4;text-align:center;line-height:1.2}
.chain-result{margin-top:20px;background:linear-gradient(90deg,var(--critical-border),var(--critical));
  border-radius:6px;padding:14px 18px;text-align:center}
.chain-result .cr-main{font-size:15px;font-weight:800;letter-spacing:1px}
.chain-result .cr-sub{font-size:10.5px;letter-spacing:1.6px;color:#FEE;margin-top:3px}
.chain-foot{font-size:11.5px;color:#93A9C4;margin-top:12px;text-align:center}

/* ---------- Timeline ---------- */
.timeline{position:relative;padding-left:26px;border-left:2px solid var(--stone);margin-top:12px}
.tl-item{position:relative;padding-bottom:16px}
.tl-item::before{content:'';position:absolute;left:-33px;top:5px;width:11px;height:11px;border-radius:50%;
  border:2px solid var(--paper);background:var(--navy-mid)}
.tl-item.sev-critical::before{background:var(--critical)}
.tl-item.sev-high::before{background:var(--high)}
.tl-item.sev-medium::before{background:var(--medium)}
.tl-item.sev-low::before{background:var(--low)}
.tl-time{font-family:'IBM Plex Mono',monospace;font-size:11.5px;font-weight:700;color:var(--navy-deep)}
.tl-event{font-size:13.5px;color:var(--slate)}

/* ---------- Findings ---------- */
.title-sev-count{display:inline-block;font-size:14px;padding:2px 11px;border-radius:14px;
  vertical-align:middle;margin-left:8px;font-weight:700}
.critical-badge{background:var(--critical-bg);color:var(--critical-border)}
.high-badge{background:var(--high-bg);color:var(--high-border)}
.medium-badge{background:var(--medium-bg);color:var(--medium-border)}
.low-badge{background:var(--low-bg);color:var(--low-border)}

.finding-card{background:var(--paper);border:1px solid var(--stone);border-radius:7px;margin-bottom:16px;
  overflow:hidden;border-left:4px solid var(--info)}
.finding-card[data-severity=critical]{border-left-color:var(--critical)}
.finding-card[data-severity=high]{border-left-color:var(--high)}
.finding-card[data-severity=medium]{border-left-color:var(--medium)}
.finding-card[data-severity=low]{border-left-color:var(--low)}
.exploit-banner{background:linear-gradient(90deg,var(--critical-border),var(--critical));color:#fff;
  font-size:11.5px;font-weight:700;letter-spacing:.6px;padding:6px 18px}
.finding-header{display:flex;align-items:flex-start;gap:14px;padding:16px 18px;cursor:pointer;
  background:linear-gradient(180deg,#fff,#FCFBF8)}
.finding-header:hover{background:var(--cream)}
.finding-id{font-family:'IBM Plex Mono',monospace;font-size:11px;font-weight:700;padding:3px 9px;
  border-radius:3px;background:var(--navy-deep);color:var(--gold-bright);flex-shrink:0;white-space:nowrap}
.finding-title-block{min-width:0;flex:1}
.finding-title{font-size:17px;font-weight:700;color:var(--navy-deep);line-height:1.3;
  overflow-wrap:anywhere;margin-bottom:5px}
.finding-meta{display:flex;flex-wrap:wrap;gap:5px 14px;font-size:11.5px;color:var(--muted)}
.finding-meta span{overflow-wrap:anywhere}
.finding-cvss{text-align:center;flex-shrink:0;padding:5px 11px;border-radius:5px;background:var(--cream);
  border:1px solid var(--stone)}
.cvss-label{font-size:8.5px;text-transform:uppercase;letter-spacing:1px;color:var(--muted)}
.cvss-value{font-size:21px;font-weight:800;line-height:1.1}
.cvss-value.critical{color:var(--critical)}
.cvss-value.high{color:var(--high)}
.cvss-value.medium{color:var(--medium-border)}
.cvss-value.low{color:var(--low-border)}
.expand-toggle{color:var(--muted);font-size:12px;flex-shrink:0;align-self:center;transition:.2s}
.finding-card.collapsed .finding-body{display:none}
.finding-card.collapsed .expand-toggle{transform:rotate(-90deg)}
.finding-body{padding:4px 18px 20px;border-top:1px solid var(--stone)}
.finding-section{margin-top:16px}
.finding-section-title{font-size:11px;text-transform:uppercase;letter-spacing:1.4px;font-weight:700;
  color:var(--navy-primary);margin-bottom:7px;padding-left:14px;position:relative}
.finding-section-title::before{content:'';position:absolute;left:0;top:4px;width:7px;height:7px;
  border-radius:2px;background:var(--gold-primary)}
.finding-section p,.finding-section li{font-size:13.5px}
.code-block{position:relative;background:var(--navy-deep);border-radius:5px;margin:6px 0;overflow:hidden}
.code-block pre{padding:14px 16px;overflow-x:auto;margin:0}
.code-block code{font-family:'IBM Plex Mono',monospace;font-size:12px;color:#D8E2EE;
  line-height:1.55;white-space:pre;display:block}
.copy-btn{position:absolute;top:7px;right:7px;font-size:10.5px;padding:3px 9px;border-radius:3px;
  background:rgba(255,255,255,.1);border:1px solid rgba(255,255,255,.22);color:#CBD5E0;cursor:pointer;
  font-family:inherit;z-index:2}
.copy-btn:hover{background:var(--gold-primary);border-color:var(--gold-bright);color:#fff}
.kv-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(215px,1fr));gap:10px;margin-top:6px}
.kv{background:var(--cream);border:1px solid var(--stone);border-radius:4px;padding:9px 11px}
.kv .k{font-size:9.5px;text-transform:uppercase;letter-spacing:1.1px;color:var(--muted);font-weight:600}
.kv .v{font-size:12.5px;color:var(--charcoal);overflow-wrap:anywhere}
.validation-box{background:#F4F8F4;border:1px solid #CBE3CB;border-left:3px solid var(--low-border);
  border-radius:5px;padding:13px 15px;margin-top:6px}
.validation-box .vrow{font-size:12.5px;margin-bottom:5px}
.validation-box .vrow b{color:var(--navy-primary)}

/* ---------- Remediation ---------- */
.prio-block{background:var(--paper);border:1px solid var(--stone);border-radius:6px;padding:16px 18px;
  margin-bottom:14px;border-left:4px solid var(--navy-mid)}
.prio-block.p0{border-left-color:var(--critical)}
.prio-block.p1{border-left-color:var(--high)}
.prio-block.p2{border-left-color:var(--medium)}
.prio-block.p3{border-left-color:var(--low)}
.prio-head{display:flex;align-items:baseline;gap:10px;margin-bottom:9px}
.prio-level{font-size:15px;font-weight:800;color:var(--navy-deep)}
.prio-window{font-size:11px;text-transform:uppercase;letter-spacing:1.2px;color:var(--muted)}
.qw-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(245px,1fr));gap:10px}
.qw{background:var(--gold-mist);border:1px solid var(--line);border-radius:5px;padding:11px 13px}
.qw .qw-ref{font-family:'IBM Plex Mono',monospace;font-size:10.5px;font-weight:700;color:var(--gold-deep)}
.qw .qw-title{font-size:13.5px;font-weight:600;color:var(--navy-deep)}
.qw .qw-effort{font-size:11.5px;color:var(--slate)}

/* ---------- Obs / disclosure ---------- */
.obs-card{background:var(--paper);border:1px solid var(--stone);border-left:3px solid var(--silver);
  border-radius:6px;padding:14px 16px;margin-bottom:11px}
.obs-card h4{font-size:14px;margin-bottom:4px}
.obs-caveat{font-size:12px;font-style:italic;color:var(--muted);margin-top:6px}

.back-to-top{position:fixed;bottom:26px;right:26px;width:42px;height:42px;border-radius:50%;
  background:var(--navy-deep);color:var(--gold-bright);border:2px solid var(--gold-primary);
  cursor:pointer;font-size:17px;display:none;z-index:800}
.back-to-top.show{display:block}

.report-footer{margin-left:var(--sidebar-w);background:var(--navy-deep);color:#B8C9DC;padding:34px 44px;
  font-size:12.5px}
.report-footer h5{color:var(--gold-bright);font-size:10.5px;text-transform:uppercase;letter-spacing:1.6px;
  margin-bottom:7px}
.footer-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(250px,1fr));gap:26px;
  padding-top:18px;border-top:1px solid rgba(255,255,255,.14);margin-top:18px}

@media(max-width:960px){
  .sidebar{position:static;width:100%;height:auto;border-right:none;border-bottom:3px solid var(--gold-primary)}
  .main-content,.cover,.report-footer{margin-left:0;padding-left:20px;padding-right:20px}
  .cover-title{font-size:32px}
}
@media print{
  .sidebar,.back-to-top,.copy-btn,.progress-bar{display:none!important}
  .main-content,.cover,.report-footer{margin-left:0}
  .finding-card{page-break-inside:avoid;border:1px solid #999}
  .finding-card.collapsed .finding-body{display:block!important}
  body{background:#fff}
}
"""

JS = """
function copyCode(btn){
  var block=btn.parentElement.querySelector('code')||btn.parentElement.querySelector('pre');
  if(!block)return;
  navigator.clipboard.writeText(block.innerText).then(function(){
    var t=btn.textContent;btn.textContent='Copied';setTimeout(function(){btn.textContent=t;},1400);
  });
}
(function(){
  var cards=document.querySelectorAll('.finding-card');

  var search=document.getElementById('search');
  if(search){
    search.addEventListener('input',function(){
      var q=this.value.toLowerCase().trim();
      cards.forEach(function(c){
        c.style.display=(!q||c.innerText.toLowerCase().indexOf(q)>-1)?'':'none';
      });
    });
  }

  document.querySelectorAll('.filter-chip').forEach(function(chip){
    chip.addEventListener('click',function(){
      document.querySelectorAll('.filter-chip').forEach(function(c){c.classList.remove('active');});
      this.classList.add('active');
      var f=this.getAttribute('data-filter');
      cards.forEach(function(c){
        c.style.display=(f==='all'||c.getAttribute('data-severity')===f)?'':'none';
      });
    });
  });

  var bar=document.querySelector('.progress-bar');
  function prog(){
    var h=document.documentElement.scrollHeight-window.innerHeight;
    if(bar)bar.style.width=(h>0?(window.scrollY/h)*100:0)+'%';
  }
  window.addEventListener('scroll',prog,{passive:true});prog();

  var back=document.querySelector('.back-to-top');
  window.addEventListener('scroll',function(){
    if(back)back.classList.toggle('show',window.scrollY>500);
  },{passive:true});
  if(back)back.addEventListener('click',function(){window.scrollTo({top:0,behavior:'smooth'});});

  var links=document.querySelectorAll('.toc a'),secs=document.querySelectorAll('section[id]');
  window.addEventListener('scroll',function(){
    var cur='';
    secs.forEach(function(s){if(window.scrollY>=s.offsetTop-140)cur=s.id;});
    links.forEach(function(a){
      a.classList.toggle('active',a.getAttribute('href')==='#'+cur);
    });
  },{passive:true});
})();
"""


# ----------------------------------------------------------------------------
# Section builders
# ----------------------------------------------------------------------------
def gauge(title, big, small, label, grad_id, c1, c2):
    return f"""<div class="gauge-card">
  <h4>{e(title)}</h4>
  <svg class="gauge-svg" viewBox="0 0 200 112" preserveAspectRatio="xMidYMid meet" role="img" aria-label="{e(title)} {e(big)}">
    <path d="M 20 100 A 80 80 0 0 1 180 100" fill="none" stroke="#E2E8F0" stroke-width="14" stroke-linecap="round"/>
    <path d="M 20 100 A 80 80 0 0 1 180 100" fill="none" stroke="url(#{grad_id})" stroke-width="14" stroke-linecap="round"/>
    <defs><linearGradient id="{grad_id}" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0%" stop-color="{c1}"/><stop offset="100%" stop-color="{c2}"/></linearGradient></defs>
    <text x="100" y="90" text-anchor="middle" font-family="IBM Plex Sans, sans-serif" font-size="28" font-weight="800" fill="#0A2540">{e(big)}</text>
    <text x="100" y="107" text-anchor="middle" font-family="IBM Plex Sans, sans-serif" font-size="10" fill="#4A5568">{e(small)}</text>
  </svg>
  <div class="gauge-label">{e(label)}</div>
</div>"""


def build_cover(d):
    eng = d.get("engagement", {})
    items = [
        ("Client", eng.get("client_company") or eng.get("client_name")),
        ("Assessment Date", eng.get("window_end") or eng.get("issued")),
        ("Duration", eng.get("duration")),
        ("Type", eng.get("assessment_type")),
        ("Methodology", eng.get("methodology")),
        ("Authorization", eng.get("authorization")),
    ]
    grid = "".join(
        f'<div class="cover-item"><div class="k">{e(k)}</div><div class="v">{e(v)}</div></div>'
        for k, v in items if v)
    badges = "".join(f'<span class="cover-badge">{e(b)}</span>' for b in [
        "Confidential",
        eng.get("report_id"),
        eng.get("assessment_type"),
    ] if b)
    return f"""<header class="cover" id="cover">
  <div class="cover-eyebrow">{e(eng.get('assessed_by',''))} · Authorized Penetration Test</div>
  <h1 class="cover-title">{e(eng.get('title','Security Assessment Report'))}</h1>
  <h2>{e(eng.get('target',''))}</h2>
  <div class="cover-badges">{badges}</div>
  <p class="cover-blurb">{e(eng.get('summary_blurb',''))}</p>
  <div class="cover-grid">{grid}</div>
  <div class="cover-foot">{e(eng.get('classification','Confidential · For Authorized Recipients Only'))}</div>
</header>"""


def build_coverage(d):
    cov = d.get("coverage", {})
    pd_, pt = (cov.get("phases_done") or 0), (cov.get("phases_total") or 12)
    vd, vt = cov.get("vrt_done", 0), cov.get("vrt_total", 0)
    pct = f"{round(100 * pd_ / pt)}%" if pt else "—"
    vpct = f"{round(100 * vd / vt)}%" if vt else "—"
    hosts = cov.get("hosts_tested") or sum(
        1 for a in d.get("assets", []) if a.get("kind") == "hostname")
    # The enumerated attack surface. hosts_enumerated is everything DNS/CT
    # surfaced, tested or not — the gap between it and hosts_tested is exactly
    # what a reader needs to see, because untested hosts are where a report's
    # assurance quietly ends.
    eps = cov.get("endpoints_enumerated")
    henum = cov.get("hosts_enumerated")
    host_sub = "hosts in scope"
    if isinstance(henum, int) and henum > hosts:
        host_sub = f"{hosts} tested of {henum} found"

    gauges = "".join([
        gauge("Methodology", pct, f"{pd_}/{pt} phases",
              "OWASP / WSTG-aligned phases completed", "g1", "#0A2540", "#3182CE"),
        gauge("VRT Coverage", vpct, f"{vd}/{vt} checks",
              "Vulnerability Rating Taxonomy checklist", "g2", "#B8860B", "#D69E2E"),
        gauge("Hosts Tested", str(hosts), host_sub,
              ", ".join(a["name"] for a in d.get("assets", [])
                        if a.get("kind") == "hostname")[:120], "g3", "#38A169", "#68D391"),
        gauge("Attack Surface", str(eps) if isinstance(eps, int) else "—",
              "endpoints enumerated",
              "Endpoints, routes and services enumerated before testing "
              "(playbook step 11). Every 'Not Vulnerable' decision is scoped "
              "to this surface.", "g4", "#805AD5", "#B794F4"),
        gauge("Intel Entries", str(cov.get("intel_entries", 0)),
              "subs, tech, params, artifacts",
              "Intelligence entries logged during engagement", "g5", "#0987A0", "#4FD1C5"),
    ])

    phases = [p.get("name") for p in d.get("phase_log", []) if p.get("name")]
    checklist = "".join(f"<li>{e(p)}</li>" for p in phases)

    rows = "".join(
        f"<tr><td><code>{e(a['name'])}</code></td><td>{e(a.get('findings', 0))}</td>"
        f"<td>{e(a.get('coverage', 'N/A'))}</td></tr>"
        for a in d.get("assets", []) if a.get("kind") == "hostname")

    lim = d.get("scope", {}).get("limitations") or []
    lim_block = (f'<div class="callout"><div class="callout-title">Testing Limitations</div>'
                 f'{ul(lim)}</div>') if lim else ""

    return f"""<section id="coverage">
  <div class="section-eyebrow">Scope &amp; Methodology</div>
  <h2 class="section-title">Coverage &amp; Methodology</h2>
  <p class="section-sub">{pd_} of {pt} methodology phases completed.
    {vd}/{vt} VRT checks executed. {e(cov.get('intel_entries', 0))} intelligence entries logged.
    Validation status: <strong>{e(cov.get('validation_status', 'PASSED'))}</strong> ·
    {e(cov.get('blocking_violations', 0))} blocking violations ·
    {e(cov.get('warning_violations', 0))} warning violations.</p>
  <div class="coverage-grid">{gauges}</div>
  <div class="methodology-checklist" style="margin-top:26px">
    <h4>OWASP / WSTG Methodology — {pt} Phases</h4>
    <ul class="checklist">{checklist}</ul>
  </div>
  {lim_block}
  <h3 class="subsection-title">Per-Asset Coverage</h3>
  <div class="table-wrap"><table>
    <thead><tr><th>Asset</th><th>Findings</th><th>Coverage</th></tr></thead>
    <tbody>{rows}</tbody></table></div>
</section>"""


def build_attack_surface(d):
    cards = "".join(
        f'<div class="surface-card {"tech" if a.get("kind") == "tech" else "hostname"}">'
        f'<h4>{e(a["name"])}</h4><p>{e(a.get("note", ""))}</p></div>'
        for a in d.get("assets", []))
    oos = d.get("scope", {}).get("out_of_scope") or []
    oos_block = (f'<div class="callout"><div class="callout-title">Explicitly Out of Scope</div>'
                 f'{ul(oos)}</div>') if oos else ""
    return f"""<section id="attack-surface">
  <div class="section-eyebrow">Scope · Attack Surface</div>
  <h2 class="section-title">Hosts &amp; Endpoints in Scope</h2>
  <p class="section-sub">Assets probed during the engagement, with the technology components
    observed on each.</p>
  <div class="surface-grid">{cards}</div>
  {oos_block}
</section>"""


def build_stats(d, counts):
    findings = d.get("findings", [])
    exploited = sum(1 for f in findings if f.get("status") == "Confirmed exploited")
    scores = [(f.get("cvss") or {}).get("score", 0) for f in findings]
    top = max(scores) if scores else 0
    cards = [
        ("stat-critical", counts["critical"], "Critical Findings",
         "Immediate action required"),
        ("stat-high", counts["high"], "High Findings", "Remediate within 7 days"),
        ("stat-gold", len(findings), "Total Confirmed", "All manually validated"),
        ("stat-critical", exploited, "Confirmed Exploited",
         "Impact demonstrated end-to-end"),
        ("stat-gold", top, "Highest CVSS 3.1", "Base score"),
        ("stat-low", len(d.get("positive_findings", [])), "Controls Working",
         "Verified-correct security controls"),
    ]
    grid = "".join(
        f'<div class="stat-card {c}"><div class="stat-number">{e(n)}</div>'
        f'<div class="stat-label">{e(l)}</div><div class="stat-trend">{e(t)}</div></div>'
        for c, n, l, t in cards)
    return f"""<section id="key-statistics">
  <div class="section-eyebrow">At a Glance</div>
  <h2 class="section-title">Key Statistics</h2>
  <div class="stats-grid">{grid}</div>
</section>"""


def build_exec_summary(d, counts):
    ex = d.get("executive_summary", {})
    posture = (ex.get("posture") or "Medium")
    glance = "".join(
        f'<li><span class="gid">{e(g.get("id", ""))}</span>{e(g.get("text", ""))}</li>'
        for g in ex.get("at_a_glance", []))
    glance_block = (f'<h3 class="subsection-title">Findings at a Glance</h3>'
                    f'<ul class="glance-list">{glance}</ul>') if glance else ""
    summary_line = (f"{counts['critical']} Critical, {counts['high']} High, "
                    f"{counts['medium']} Medium and {counts['low']} Low severity "
                    f"findings were confirmed.")
    return f"""<section id="executive-summary">
  <div class="section-eyebrow">Overview</div>
  <h2 class="section-title">Overall Risk Posture:
    <span class="risk-badge risk-{posture.lower()}">{e(posture)}</span></h2>
  <p class="section-sub">{summary_line}</p>
  {paras(ex.get('narrative'))}
  {glance_block}
</section>"""


def build_risk_assessment(d):
    ra = d.get("risk_assessment", {})
    tiers = "".join(
        f'<h3 class="subsection-title">{e(t.get("title", ""))}</h3>{ul(t.get("items"))}'
        for t in ra.get("tiers", []))
    patterns = "".join(
        f'<div class="callout"><div class="callout-title">{e(p.get("title", ""))}</div>'
        f'<p>{e(p.get("detail", ""))}</p></div>'
        for p in ra.get("systemic_patterns", []))
    ctx = ra.get("business_context")
    ctx_block = (f'<h3 class="subsection-title">Business Context &amp; '
                 f'Exploitation Complexity</h3><p>{e(ctx)}</p>') if ctx else ""
    pat_block = (f'<h3 class="subsection-title">Systemic Patterns</h3>'
                 f'{patterns}') if patterns else ""
    return f"""<section id="risk-assessment">
  <div class="section-eyebrow">Overview</div>
  <h2 class="section-title">Likelihood × Impact Analysis</h2>
  {tiers}{ctx_block}{pat_block}
</section>"""


def build_severity_distribution(d, counts):
    total = sum(counts.values()) or 1
    bars = "".join(
        f'<div class="bar-row"><div class="bar-label">{SEV_LABEL[s]}</div>'
        f'<div class="bar-track"><div class="bar-fill" style="width:{max(3, round(100 * counts[s] / total))}%;'
        f'background:{SEV_HEX[s]}">{counts[s]}</div></div></div>'
        for s in SEVS)

    buckets = Counter()
    for f in d.get("findings", []):
        sc = float((f.get("cvss") or {}).get("score", 0))
        key = ("9.0–10.0" if sc >= 9 else "7.0–8.9" if sc >= 7
               else "4.0–6.9" if sc >= 4 else "0.1–3.9")
        buckets[key] += 1
    order = ["9.0–10.0", "7.0–8.9", "4.0–6.9", "0.1–3.9"]
    cols = [SEV_HEX["critical"], SEV_HEX["high"], SEV_HEX["medium"], SEV_HEX["low"]]
    mx = max(buckets.values()) if buckets else 1
    cvss_bars = "".join(
        f'<div class="bar-row"><div class="bar-label">{k}</div>'
        f'<div class="bar-track"><div class="bar-fill" style="width:{max(3, round(100 * buckets.get(k, 0) / mx))}%;'
        f'background:{c}">{buckets.get(k, 0)}</div></div></div>'
        for k, c in zip(order, cols))

    return f"""<section id="severity-distribution">
  <div class="section-eyebrow">Visual Analysis</div>
  <h2 class="section-title">Severity Distribution</h2>
  <div class="chart-card"><div class="chart-title">Findings by Severity</div>{bars}</div>
  <div class="chart-card"><div class="chart-title">CVSS 3.1 Score Distribution</div>{cvss_bars}</div>
</section>"""


def build_heatmap(d):
    impacts = ["Critical", "High", "Medium", "Low"]
    likes = ["Low", "Medium", "High"]
    grid = {(i, l): [] for i in impacts for l in likes}
    for f in d.get("findings", []):
        i = (f.get("impact") or "Low").capitalize()
        l = (f.get("likelihood") or "Low").capitalize()
        if (i, l) in grid:
            grid[(i, l)].append(f.get("id", ""))

    def cls(i, l, n):
        if not n:
            return "hm-empty"
        rank = {"Critical": 3, "High": 2, "Medium": 1, "Low": 0}[i] + \
               {"High": 2, "Medium": 1, "Low": 0}[l]
        return "hm-crit" if rank >= 4 else "hm-high" if rank == 3 \
            else "hm-med" if rank == 2 else "hm-low"

    rows = ""
    for i in impacts:
        cells = ""
        for l in likes:
            ids = grid[(i, l)]
            cells += (f'<td class="{cls(i, l, len(ids))}">'
                      f'<div class="cell-n">{len(ids) if ids else "—"}</div>'
                      f'<div class="cell-ids">{e(", ".join(ids))}</div></td>')
        rows += f'<tr><th style="text-align:right">{i} impact</th>{cells}</tr>'

    head = "".join(f"<th>{l} likelihood</th>" for l in likes)
    return f"""<section id="risk-heatmap">
  <div class="section-eyebrow">Visual Analysis</div>
  <h2 class="section-title">Risk Heatmap Matrix</h2>
  <p class="section-sub">Confirmed findings plotted by exploitation likelihood against
    business impact. Cells toward the upper right demand the fastest response.</p>
  <div class="table-wrap"><table class="heatmap">
    <thead><tr><th></th>{head}</tr></thead><tbody>{rows}</tbody></table></div>
</section>"""


def build_kill_chain(d):
    chains = d.get("attack_chains") or []
    if not chains:
        return ""
    blocks = ""
    for ch in chains:
        steps = ch.get("steps", [])
        flow = ""
        for idx, s in enumerate(steps):
            # Where a defender could have caught this step. Optional per step;
            # rendered only when present, so existing engagements are unaffected.
            det = s.get("detection")
            det_html = ""
            if det:
                det_html = (f'<div class="cs-detect"><span class="cs-detect-tag">'
                            f'DETECTION OPPORTUNITY</span>{ul(det) if isinstance(det, list) else e(det)}'
                            f'</div>')
            flow += f"""<div class="chain-step">
  <div class="cs-ref">Step {idx + 1} · {e(s.get('ref', ''))}</div>
  <div class="cs-label">{e(s.get('label', ''))}</div>
  <div class="cs-endpoint">{e(s.get('endpoint', ''))}</div>
  {ul(s.get('detail'))}
  {det_html}
</div>"""
            if idx < len(steps) - 1:
                flow += (f'<div class="chain-arrow">→<span>'
                         f'{e(s.get("transition", ""))}</span></div>')
        result = ""
        if ch.get("result"):
            result = (f'<div class="chain-result">'
                      f'<div class="cr-main">{e(ch["result"])}</div>'
                      f'<div class="cr-sub">{e(ch.get("result_note", ""))}</div></div>')
        foot = (f'<div class="chain-foot">{e(ch["footnote"])}</div>'
                if ch.get("footnote") else "")
        badge = ("" if ch.get("validated") else
                 '<div class="callout warn"><div class="callout-title">Partially validated chain'
                 '</div><p>Not every link in this chain was independently validated. '
                 'The end state is described as a potential outcome, not a demonstrated one.</p></div>')
        blocks += f"""{badge}<div class="chain">
  <p class="chain-intro">{e(ch.get('intro', ''))}</p>
  <div class="chain-flow">{flow}</div>
  {result}{foot}
</div>"""
    return f"""<section id="kill-chain">
  <div class="section-eyebrow">Visual Analysis</div>
  <h2 class="section-title">Attack Chains</h2>
  {blocks}
</section>"""


def build_timeline(d):
    tl = d.get("timeline") or []
    if not tl:
        return ""
    items = "".join(
        f'<div class="tl-item sev-{e((t.get("severity") or "info").lower())}">'
        f'<div class="tl-time">{e(t.get("time", ""))}</div>'
        f'<div class="tl-event">{e(t.get("event", ""))}</div></div>'
        for t in tl)
    return f"""<section id="assessment-timeline">
  <div class="section-eyebrow">Visual Analysis</div>
  <h2 class="section-title">Assessment Timeline</h2>
  <p class="section-sub">Chronological view of the engagement window showing discovery
    events and severity progression.</p>
  <div class="timeline">{items}</div>
</section>"""


def finding_card(f):
    sev = (f.get("severity") or "low").lower()
    cvss = f.get("cvss") or {}
    banner = (f'<div class="exploit-banner">{e(f["exploit_banner"])}</div>'
              if f.get("exploit_banner") else "")
    meta = " ".join(f"<span>{e(m)}</span>" for m in [
        f"📍 {f.get('endpoint', '')}",
        f"🖥 {f.get('host', '')}" if f.get("host") else "",
        f"🎯 {f.get('param_location', '')}" if f.get("param_location") else "",
        f"🏷 {f.get('cwe', '')}" if f.get("cwe") else "",
        f"📊 Status: {f.get('status', '')}",
    ] if m and not m.endswith(" "))

    def sec(title, body):
        return (f'<div class="finding-section"><div class="finding-section-title">{title}</div>'
                f"{body}</div>") if body else ""

    kv_items = [("Preconditions", f.get("preconditions")),
                ("Affected Scope", f.get("affected_scope")),
                ("OWASP Top 10", f.get("owasp_top10")),
                ("WSTG", f.get("wstg")),
                ("CVSS Vector", cvss.get("vector")),
                ("Likelihood × Impact",
                 f"{f.get('likelihood', '')} × {f.get('impact', '')}")]
    kv = "".join(f'<div class="kv"><div class="k">{e(k)}</div><div class="v">{e(v)}</div></div>'
                 for k, v in kv_items if v and str(v).strip(" ×"))

    v = f.get("validation", {})
    vrows = [("Verdict", v.get("verdict")),
             ("Reproductions", f"{v.get('reproductions', '')} independent"
              f"{', one from a clean session' if v.get('fresh_session') else ''}"),
             ("Determinism", "Deterministic" if v.get("deterministic")
              else v.get("success_rate", "")),
             ("Control test", v.get("control_test")),
             ("Trust boundary", v.get("trust_boundary")),
             ("False-positive checks", "; ".join(v.get("fp_checks", []))),
             ("Counter-argument", v.get("counter_argument"))]
    vbox = "".join(f'<div class="vrow"><b>{e(k)}:</b> {e(val)}</div>'
                   for k, val in vrows if val and str(val).strip())

    chains = f.get("chains_with") or []
    chain_block = (f"<p>Chains with: " +
                   ", ".join(f"<code>{e(c)}</code>" for c in chains) + "</p>") if chains else ""

    return f"""<article class="finding-card collapsed" data-severity="{e(sev)}" id="finding-{e(f.get('id', ''))}">
  {banner}
  <header class="finding-header" onclick="this.parentElement.classList.toggle('collapsed')">
    <span class="finding-id">{e(f.get('id', ''))}</span>
    <div class="finding-title-block">
      <h3 class="finding-title">{e(f.get('title', ''))}</h3>
      <div class="finding-meta">{meta}</div>
    </div>
    <div class="finding-cvss">
      <div class="cvss-label">CVSS 3.1</div>
      <div class="cvss-value {e(sev)}">{e(cvss.get('score', '—'))}</div>
    </div>
    <div class="expand-toggle">▼</div>
  </header>
  <div class="finding-body">
    {sec("Description", f"<p>{e(f.get('description', ''))}</p>")}
    {sec("Technical Details / Root Cause", f"<p>{e(f.get('technical_details', ''))}</p>")}
    {sec("Key Facts", f'<div class="kv-grid">{kv}</div>' if kv else "")}
    {sec("Steps to Reproduce", ol(f.get("steps_to_reproduce")))}
    {sec("Proof of Concept", f'<div class="code-block"><button class="copy-btn" onclick="copyCode(this)">Copy</button><pre><code>{e(f.get("poc", ""))}</code></pre></div>')}
    {sec("Evidence", embed_evidence_files(f))}
    {sec("Screenshot Evidence", embed_images(f))}
    {sec("Impact", ul(f.get("impact_bullets")))}
    {sec("Attack Scenario", f"<p>{e(f.get('attack_scenario', ''))}</p>" if f.get("attack_scenario") else "")}
    {sec("Risk Rationale", f"<p>{e(f.get('risk_rationale', ''))}</p>" if f.get("risk_rationale") else "")}
    {sec("Validation Record", f'<div class="validation-box">{vbox}</div>' if vbox else "")}
    {sec("Remediation", ol(f.get("remediation")))}
    {sec("Defense in Depth", ul(f.get("defense_in_depth")))}
    {sec("Retest Criteria", f"<p>{e(f.get('retest_criteria', ''))}</p>")}
    {sec("Chaining", chain_block)}
  </div>
</article>"""


def build_findings(d, counts):
    out = ""
    n = 0
    for sev in SEVS:
        group = [f for f in d.get("findings", [])
                 if (f.get("severity") or "").lower() == sev]
        if not group:
            continue
        n += 1
        group.sort(key=lambda f: -float((f.get("cvss") or {}).get("score", 0)))
        cards = "".join(finding_card(f) for f in group)
        out += f"""<section id="findings-{sev}">
  <div class="section-eyebrow">Detailed Findings · {SEV_LABEL[sev].upper()}</div>
  <h2 class="section-title">{SEV_LABEL[sev]} Findings
    <span class="title-sev-count {sev}-badge">{len(group)}</span></h2>
  <p class="section-sub">Each card was confirmed by reproducing the behaviour against the
    target. Click a header to expand the full technical detail, proof of concept, validation
    record, and remediation guidance.</p>
  {cards}
</section>"""
    if not out:
        out = """<section id="findings-none">
  <div class="section-eyebrow">Detailed Findings</div>
  <h2 class="section-title">Detailed Findings</h2>
  <p class="section-sub">No vulnerabilities were identified within the tested scope and
    assessment limitations.</p>
</section>"""
    return out


def build_summary_table(d):
    rows = "".join(
        f'<tr><td><code>{e(f.get("id"))}</code></td><td>{e(f.get("title"))}</td>'
        f'<td><span class="pill pill-{e((f.get("severity") or "low").lower())}">'
        f'{SEV_LABEL.get((f.get("severity") or "low").lower(), "")}</span></td>'
        f'<td>{e((f.get("cvss") or {}).get("score", ""))}</td>'
        f'<td><code>{e(f.get("endpoint", ""))}</code></td>'
        f'<td>{e(f.get("status", ""))}</td></tr>'
        for f in sorted(d.get("findings", []),
                        key=lambda x: (SEVS.index((x.get("severity") or "low").lower()),
                                       -float((x.get("cvss") or {}).get("score", 0)))))
    if not rows:
        return ""
    return f"""<h3 class="subsection-title">Vulnerability Summary</h3>
<div class="table-wrap"><table>
  <thead><tr><th>ID</th><th>Finding</th><th>Severity</th><th>CVSS</th>
    <th>Affected Area</th><th>Status</th></tr></thead>
  <tbody>{rows}</tbody></table></div>"""


def build_coverage_section(d):
    fc = d.get("functional_coverage") or []
    pill = {"Finding Identified": "pill-bad", "Not Vulnerable": "pill-ok",
            "Tested": "pill-ok"}
    rows = "".join(
        f'<tr><td>{e(x.get("function"))}</td>'
        f'<td><span class="pill {pill.get(x.get("decision"), "pill-na")}">'
        f'{e(x.get("decision"))}</span></td><td>{e(x.get("note", ""))}</td></tr>'
        for x in fc)
    fc_block = f"""<h3 class="subsection-title">Functional Coverage</h3>
<div class="table-wrap"><table>
  <thead><tr><th>Application Function</th><th>Decision</th><th>Note</th></tr></thead>
  <tbody>{rows}</tbody></table></div>""" if rows else ""

    rm = d.get("role_matrix") or {}
    rm_block = ""
    if rm.get("roles") and rm.get("rows"):
        head = "".join(f"<th>{e(r)}</th>" for r in rm["roles"])
        body = "".join(
            "<tr><td>" + e(r.get("function", "")) + "</td>" +
            "".join(f'<td>{e(c)}</td>' for c in r.get("results", [])) + "</tr>"
            for r in rm["rows"])
        rm_block = f"""<h3 class="subsection-title">Role-Based Access Matrix</h3>
<div class="table-wrap"><table>
  <thead><tr><th>Function</th>{head}</tr></thead><tbody>{body}</tbody></table></div>"""

    phase_rows = "".join(
        f'<tr><td>{e(p.get("phase"))}</td><td>{e(p.get("name"))}</td>'
        f'<td>{e(p.get("status"))}</td><td>{e(p.get("note", ""))}</td></tr>'
        for p in d.get("phase_log", []))
    ph_block = f"""<h3 class="subsection-title">Methodology Phase Log</h3>
<div class="table-wrap"><table>
  <thead><tr><th>#</th><th>Phase</th><th>Status</th><th>Note</th></tr></thead>
  <tbody>{phase_rows}</tbody></table></div>""" if phase_rows else ""

    return f"""<section id="testing-coverage">
  <div class="section-eyebrow">Assurance</div>
  <h2 class="section-title">Security Testing Coverage</h2>
  <p class="section-sub">Every meaningful application function carries an explicit testing
    decision. Nothing was silently skipped.</p>
  {build_summary_table(d)}{fc_block}{rm_block}{ph_block}
</section>"""


def build_remediation(d):
    rem = d.get("remediation", {})
    blocks = ""
    for p in rem.get("priorities", []):
        lvl = (p.get("level") or "P3").lower()
        blocks += f"""<div class="prio-block {e(lvl)}">
  <div class="prio-head"><span class="prio-level">{e(p.get('level', ''))}</span>
    <span class="prio-window">{e(p.get('window', ''))}</span></div>
  {ul(p.get('items'))}
</div>"""
    qw = "".join(
        f'<div class="qw"><div class="qw-ref">{e(q.get("ref", ""))}</div>'
        f'<div class="qw-title">{e(q.get("title", ""))}</div>'
        f'<div class="qw-effort">{e(q.get("effort", ""))}</div></div>'
        for q in rem.get("quick_wins", []))
    qw_block = (f'<h3 class="subsection-title">Quick Wins — single change each</h3>'
                f'<div class="qw-grid">{qw}</div>') if qw else ""
    lt = rem.get("long_term") or []
    lt_block = (f'<h3 class="subsection-title">Longer-Term Investments</h3>'
                f'{ul(lt)}') if lt else ""
    return f"""<section id="remediation">
  <div class="section-eyebrow">Action Items</div>
  <h2 class="section-title">Remediation Roadmap</h2>
  {blocks}{qw_block}{lt_block}
</section>"""


def build_positives(d):
    pf = d.get("positive_findings") or []
    if not pf:
        return ""
    cards = "".join(
        f'<div class="positive-card"><h4>{e(p.get("title", ""))}</h4>'
        f'<p>{e(p.get("detail", ""))}</p></div>' for p in pf)
    return f"""<section id="positive-findings">
  <div class="section-eyebrow">Appendix A</div>
  <h2 class="section-title">What Works Well</h2>
  <p class="section-sub">Security controls verified to be operating correctly. These should
    be preserved through the remediation effort and covered by regression tests.</p>
  <div class="positive-grid">{cards}</div>
</section>"""


def build_observations(d):
    obs = d.get("observations") or []
    if not obs:
        return ""
    cards = "".join(
        f'<div class="obs-card"><h4>{e(o.get("title", ""))} '
        f'<span class="pill pill-info">{e(o.get("verdict", ""))}</span></h4>'
        f'<p><code>{e(o.get("endpoint", ""))}</code></p>'
        f'<p>{e(o.get("detail", ""))}</p>'
        f'<p class="obs-caveat">{e(o.get("caveat", ""))}</p></div>' for o in obs)
    return f"""<section id="observations">
  <div class="section-eyebrow">Appendix B</div>
  <h2 class="section-title">Unconfirmed Observations &amp; Hardening Notes</h2>
  <p class="section-sub">Items below did not clear the verification gate and are excluded
    from the vulnerability summary and severity counts. They are recorded for completeness
    and as candidates for a follow-up assessment with deeper access.</p>
  {cards}
</section>"""


def build_disclosure(d):
    dis = d.get("disclosure") or {}
    ma = "".join(
        f'<li><code>{e(m.get("identifier", ""))}</code> — {e(m.get("detail", ""))}</li>'
        for m in dis.get("modified_accounts", []))
    ta = "".join(
        f'<li><strong>{e(t.get("group", ""))}:</strong> {e(t.get("detail", ""))}</li>'
        for t in dis.get("test_accounts", []))
    ma_block = (f'<h3 class="subsection-title">Modified Real Accounts</h3><ul>{ma}</ul>'
                if ma else "")
    ta_block = (f'<h3 class="subsection-title">Test Accounts Created</h3><ul>{ta}</ul>'
                if ta else "")
    ar = dis.get("artifacts_to_revoke") or []
    ar_block = (f'<h3 class="subsection-title">Artifacts to Revoke / Clean</h3>'
                f'{ul(ar)}') if ar else ""
    warn = ('<div class="callout warn"><div class="callout-title">Accounts Affected by '
            'Exploitation</div><p>The accounts listed below were modified during proof-of-'
            'concept execution and must be treated as compromised. Force password resets and '
            'audit session tokens before this report is shared beyond the assessment team.</p>'
            '</div>') if ma else ""
    return f"""<section id="disclosure">
  <div class="section-eyebrow">Appendix C</div>
  <h2 class="section-title">Disclosure &amp; Authorization</h2>
  <p class="section-sub">{e(dis.get('intro', ''))}</p>
  {warn}{ma_block}{ta_block}{ar_block}
  <div class="callout"><div class="callout-title">Authorization Statement</div>
    <p>{e(dis.get('authorization_statement', ''))}</p></div>
</section>"""


def build_sidebar(d, counts):
    eng = d.get("engagement", {})
    total = sum(counts.values())
    chips = f'<button class="filter-chip active" data-filter="all">All <span class="count">{total}</span></button>'
    for s in SEVS:
        chips += (f'<button class="filter-chip" data-filter="{s}">{SEV_LABEL[s]} '
                  f'<span class="count">{counts[s]}</span></button>')

    def link(href, label, color):
        return (f'<a href="{href}"><span class="toc-sev" style="background:{color}">'
                f'</span>{label}</a>')

    nav = [
        ("Report", [link("#cover", "Cover Page", "#B8860B")]),
        ("Scope &amp; Methodology", [
            link("#coverage", "Coverage &amp; Methodology", "#2C5282"),
            link("#attack-surface", "Attack Surface", "#2C5282")]),
        ("Overview", [
            link("#key-statistics", "Key Statistics", "#B8860B"),
            link("#executive-summary", "Executive Summary", "#C53030"),
            link("#risk-assessment", "Risk Assessment", "#C53030")]),
        ("Visual Analysis", [
            link("#severity-distribution", "Severity Distribution", "#B8860B"),
            link("#risk-heatmap", "Risk Heatmap", "#B8860B")]
            + ([link("#kill-chain", "Attack Chains", "#C53030")]
               if d.get("attack_chains") else [])
            + ([link("#assessment-timeline", "Timeline", "#2C5282")]
               if d.get("timeline") else [])),
        ("Detailed Findings", [
            link(f"#findings-{s}", f"{SEV_LABEL[s]} ({counts[s]})", SEV_HEX[s])
            for s in SEVS if counts[s]]),
        ("Assurance", [link("#testing-coverage", "Testing Coverage", "#38A169")]),
        ("Action Items", [link("#remediation", "Remediation Roadmap", "#C53030")]),
        ("Appendix",
            ([link("#positive-findings", "What Works Well", "#38A169")]
             if d.get("positive_findings") else [])
            + ([link("#observations", "Unconfirmed Observations", "#4A5568")]
               if d.get("observations") else [])
            + [link("#disclosure", "Disclosure &amp; Auth", "#C53030")]),
    ]
    toc = "".join(
        f'<div class="toc-section"><div class="toc-eyebrow">{grp}</div>'
        + "".join(items) + "</div>"
        for grp, items in nav if items)

    return f"""<aside class="sidebar">
  <div class="sidebar-brand">
    <h2>{e(eng.get('target', ''))}</h2>
    <p>Security Assessment</p>
    <span class="domain">{e(eng.get('primary_host') or eng.get('report_id', ''))}</span>
  </div>
  <div class="search-box">
    <input type="search" id="search" placeholder="Search findings, endpoints, CWEs…"
      aria-label="Search findings">
  </div>
  <div class="severity-filter">{chips}</div>
  <nav class="toc">{toc}</nav>
  <div class="sidebar-footer">
    <div class="classification-mark">▲</div>
    <div>Confidential · Authorized Recipients</div>
  </div>
</aside>"""


def build_footer(d):
    eng = d.get("engagement", {})
    return f"""<footer class="report-footer">
  <div><strong style="color:#fff">{e(eng.get('assessed_by', ''))}</strong></div>
  <p>Security assurance, penetration testing, and continuous security validation.
     This report was produced under an authorized engagement.</p>
  <div class="footer-grid">
    <div><h5>Engagement</h5>
      <div>Assessed by: {e(eng.get('assessed_by', ''))}</div>
      <div>Client: {e(eng.get('client_name') or eng.get('target', ''))}</div>
      <div>Company: {e(eng.get('client_company', ''))}</div>
      <div>Window: {e(eng.get('window_start', ''))} → {e(eng.get('window_end', ''))}</div>
    </div>
    <div><h5>Report</h5>
      <div>ID: {e(eng.get('report_id', ''))}</div>
      <div>Issued: {e(eng.get('issued', ''))}</div>
      <div>Methodology: OWASP WSTG · NIST SP 800-115</div>
      <div>{e(eng.get('classification', ''))}</div>
    </div>
  </div>
</footer>"""


# ----------------------------------------------------------------------------
def build(d):
    counts = {s: sum(1 for f in d.get("findings", [])
                     if (f.get("severity") or "").lower() == s) for s in SEVS}
    eng = d.get("engagement", {})
    title = (f"{eng.get('title', 'Security Assessment Report')} — "
             f"{eng.get('target', '')} · {eng.get('assessed_by', '')} · Confidential")

    body = (build_cover(d)
            + '<main class="main-content">'
            + build_coverage(d)
            + build_attack_surface(d)
            + build_stats(d, counts)
            + build_exec_summary(d, counts)
            + build_risk_assessment(d)
            + build_severity_distribution(d, counts)
            + build_heatmap(d)
            + build_kill_chain(d)
            + build_timeline(d)
            + build_findings(d, counts)
            + build_coverage_section(d)
            + build_remediation(d)
            + build_positives(d)
            + build_observations(d)
            + build_disclosure(d)
            + "</main>")

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>{e(title)}</title>
<style>{CSS}</style>
</head>
<body>
<div class="progress-bar"></div>
{build_sidebar(d, counts)}
{body}
{build_footer(d)}
<button class="back-to-top" aria-label="Back to top">↑</button>
<script>{JS}</script>
</body>
</html>"""


def main():
    ap = argparse.ArgumentParser(description="Build the VAPT HTML report")
    ap.add_argument("findings", help="path to findings.json")
    ap.add_argument("-o", "--out", help="output HTML path")
    ap.add_argument("--skip-gate", action="store_true",
                    help="skip validate_findings.py (not recommended)")
    args = ap.parse_args()

    src = Path(args.findings)
    if not src.exists():
        print(f"ERROR: no such file: {src}", file=sys.stderr)
        return 2

    global BASE_DIR
    BASE_DIR = src.resolve().parent

    if not args.skip_gate:
        gate = Path(__file__).with_name("validate_findings.py")
        rc = subprocess.run([sys.executable, str(gate), str(src)]).returncode
        if rc != 0:
            print("\nReport build aborted: the Phase 13 verification gate failed.\n"
                  "Fix the blocking violations, or re-run with --skip-gate if you "
                  "are intentionally producing a draft.", file=sys.stderr)
            return 1

    try:
        data = json.loads(src.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"ERROR: {src} is not valid JSON — {exc}", file=sys.stderr)
        return 2
    out = Path(args.out) if args.out else src.with_name(
        f"{data.get('engagement', {}).get('report_id', 'report')}.html")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(build(data), encoding="utf-8")

    counts = {s: sum(1 for f in data.get("findings", [])
                     if (f.get("severity") or "").lower() == s) for s in SEVS}
    print(f"\nReport written: {out}")
    print(f"  Findings: C:{counts['critical']} H:{counts['high']} "
          f"M:{counts['medium']} L:{counts['low']}  "
          f"(+{len(data.get('observations') or [])} unconfirmed observations)")
    print(f"  Size: {out.stat().st_size / 1024:.0f} KB, self-contained")
    return 0


if __name__ == "__main__":
    sys.exit(main())
