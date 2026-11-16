"""End-to-end integrity check for the webapp-vapt skill.

Verifies that every file/anchor the skill points at actually exists, that the
agent roster matches, and that nothing references a path that was renamed.
"""
import io, os, re, sys, glob

# Self-locating: scripts/ -> skill root -> the sibling agents/ directory.
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AGENTS = os.path.join(os.path.dirname(os.path.dirname(ROOT)), 'agents')
if not os.path.isdir(AGENTS):
    AGENTS = os.path.join(os.path.expanduser('~'), '.claude', 'agents')

def read(p):
    return io.open(p, encoding='utf-8', errors='replace').read()

docs = ['SKILL.md'] + [os.path.relpath(p, ROOT).replace('\\', '/')
                       for p in glob.glob(os.path.join(ROOT, 'references', '*.md'))]
agent_files = glob.glob(os.path.join(AGENTS, 'vapt-*.md'))

errors, warns, ok = [], [], []

# ---- 1. every references/... path mentioned anywhere must exist -------------
ref_re = re.compile(r'`?(references/[A-Za-z0-9._-]+\.md)')
script_re = re.compile(r'`?(scripts/[A-Za-z0-9._-]+\.(?:py|sh))')
asset_re = re.compile(r'`?(assets/[A-Za-z0-9._-]+\.(?:json|html))')

mentioned = {}
for d in docs + [os.path.relpath(a, ROOT) for a in agent_files]:
    path = os.path.join(ROOT, d) if not d.startswith('..') else os.path.join(AGENTS, os.path.basename(d))
    if not os.path.exists(path):
        continue
    txt = read(path)
    for rx in (ref_re, script_re, asset_re):
        for m in rx.findall(txt):
            mentioned.setdefault(m, set()).add(os.path.basename(path))

for target, sources in sorted(mentioned.items()):
    if os.path.exists(os.path.join(ROOT, target)):
        ok.append(f'{target} <- referenced by {len(sources)} file(s)')
    else:
        errors.append(f'BROKEN REFERENCE: {target} does not exist '
                      f'(referenced by {", ".join(sorted(sources))})')

# ---- 2. files that exist but nothing points at --------------------------
for p in glob.glob(os.path.join(ROOT, 'references', '*.md')):
    rel = 'references/' + os.path.basename(p)
    if rel not in mentioned:
        warns.append(f'ORPHAN: {rel} exists but no document references it')
for p in glob.glob(os.path.join(ROOT, 'scripts', '*')):
    rel = 'scripts/' + os.path.basename(p)
    if os.path.isfile(p) and rel not in mentioned:
        warns.append(f'ORPHAN: {rel} exists but no document references it')

# ---- 3. agent roster: SKILL.md table vs files on disk --------------------
skill = read(os.path.join(ROOT, 'SKILL.md'))
listed = set(re.findall(r'`(vapt-[a-z-]+)`', skill))
on_disk = {os.path.basename(a)[:-3] for a in agent_files}
for a in sorted(on_disk - listed):
    warns.append(f'agent {a} exists but is not named in SKILL.md')
for a in sorted(listed - on_disk):
    errors.append(f'SKILL.md names agent {a} but {a}.md does not exist')

# ---- 4. anchors used as references/methodology.md#xyz --------------------
anchor_re = re.compile(r'references/([A-Za-z0-9._-]+\.md)#([A-Za-z0-9_-]+)')
for d in docs:
    txt = read(os.path.join(ROOT, d))
    for fname, anchor in anchor_re.findall(txt):
        tp = os.path.join(ROOT, 'references', fname)
        if not os.path.exists(tp):
            continue
        body = read(tp)
        found = (f'id="{anchor}"' in body
                 or re.search(r'^#{1,6}\s+.*'
                              # Escape each word FIRST, then join with a separator
                              # class. Escaping after inserting '[ -]' turns the class
                              # into the literal \[\ \-\], which matches nothing - so
                              # this fallback silently failed for every multi-word
                              # anchor and only surfaced where a target file had no
                              # explicit id= tag to short-circuit it.
                              + r'[\s-]+'.join(re.escape(w) for w in anchor.split('-')),
                              body, re.I | re.M))
        if not found:
            warns.append(f'{d}: anchor #{anchor} not found in {fname}')

print('=' * 70)
print('  SKILL INTEGRITY CHECK')
print('=' * 70)
print(f'  documents scanned : {len(docs)}')
print(f'  agents on disk    : {len(agent_files)}')
print(f'  link targets ok   : {len(ok)}')
print()
if errors:
    print(f'  ERRORS ({len(errors)}):')
    for e in errors:
        print('    [X]', e)
else:
    print('  ERRORS: none')
print()
if warns:
    print(f'  WARNINGS ({len(warns)}):')
    for w in warns:
        print('    [!]', w)
else:
    print('  WARNINGS: none')
print('=' * 70)
sys.exit(1 if errors else 0)
