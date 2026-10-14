#!/usr/bin/env python
"""Devil Security portal - build step.

Injects portal-state.json into assets/portal-template.html and writes the
publishable page. Refresh cycle:
    python scripts/portal_state.py <engagement-roots...>
    python scripts/build_portal.py
    <republish the artifact at the same file path>
"""
import io, json, os, sys

SKILL = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
tpl = io.open(os.path.join(SKILL, "assets", "portal-template.html"), encoding="utf-8").read()
state = io.open(os.path.join(SKILL, "portal-state.json"), encoding="utf-8").read()

# compact + make safe to sit inside a <script> block
state = json.dumps(json.loads(state), separators=(",", ":"), ensure_ascii=False)
state = state.replace("</", r"<\/")

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(SKILL, "portal.html")
io.open(out, "w", encoding="utf-8").write(tpl.replace("__PORTAL_STATE__", state))
print("portal built: %s (%.0f KB)" % (out, os.path.getsize(out) / 1024.0))
