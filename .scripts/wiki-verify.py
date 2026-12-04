"""이 위키 검사 — ingest 뒤에 스크립트가 돌린다 (CLAUDE.md §4.2 · §5.2.2).
① 교훈 `배운 곳` 인용 ⟦…⟧ 이 링크한 페이지에 글자 그대로 있나
② 교훈 페이지가 목록(lessons.md 또는 lessons/_*.md)에 정확히 한 번 있나
③ 페이지 frontmatter 가 YAML 로 파싱되나 (yaml 모듈이 없으면 건너뛰고 그 사실을 크게 알린다)
④ 끊긴 wikilink — 가리키는 이름의 파일이 볼트 어디에도 없나
종료코드: 0 = 전부 통과, 1 = 실패 있음, 2 = 실패는 없지만 ③ 을 못 돌렸음.
"""
import re, sys, pathlib, unicodedata
sys.stdout.reconfigure(encoding='utf-8', errors='surrogateescape', newline='\n')   # 윈도우 기본 인코딩은 한글·기호를 못 찍고 줄바꿈도 CRLF 다
nfc = lambda t: unicodedata.normalize('NFC', t)   # macOS 파일명은 NFD 로 올 수 있다
root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '.')
try:
    import yaml
except ImportError:
    yaml = None

def skip(rp):
    # CLAUDE.local.md 는 Claude Code 의 개인 메모(커밋 안 함)라 위키 페이지가 아니다
    return any(part.startswith('.') for part in rp.parts) or str(rp) == 'CLAUDE.local.md'

allfiles = [p for p in root.rglob('*') if p.is_file() and not skip(p.relative_to(root))]
pagelist = [p for p in allfiles if p.suffix == '.md' and p.relative_to(root).parts[0] not in ('sources',)]
pages = {p.stem: p for p in pagelist}          # 링크 대상 조회용 (slug → 파일)
NON_PAGES = {'README.md', 'index.md', 'log.md', 'inbox.md', 'CLAUDE.md', 'lessons.md'}
TOOL_DIRS = ()                                 # 위키 페이지가 아닌 폴더를 추가할 때 쓴다
names = {nfc(p.stem) for p in allfiles} | {nfc(p.name) for p in allfiles}
fails = []

# ① 인용
norm = lambda t: re.sub(r'\s+', ' ', re.sub(r'[*`]', '', t)).strip()
LINE = re.compile(r'^\s*-\s*\[\[([^\]|#]+)(?:[#|][^\]]*)?\]\]\s*⟦(.+?)⟧')
q_ok = 0
lessons_dir = root / 'lessons'
lesson_pages = sorted(p for p in lessons_dir.glob('*.md') if not p.stem.startswith('_') and p.name != 'README.md') if lessons_dir.exists() else []
for lp in lesson_pages:
    in_sec = False
    for i, l in enumerate(lp.read_text(encoding='utf-8').split('\n'), 1):
        if l.startswith('## '): in_sec = l.strip() == '## 배운 곳'; continue
        if not in_sec or not l.strip().startswith('-'): continue
        m = LINE.match(l)
        if not m: fails.append(f'인용 형식 {lp.name}:{i}'); continue
        slug, q = m.group(1).strip(), m.group(2)
        tgt = pages.get(slug)
        if not tgt: fails.append(f'인용 대상 없음 {lp.name}:{i} [[{slug}]]'); continue
        if norm(q) in norm(tgt.read_text(encoding='utf-8')): q_ok += 1
        else: fails.append(f'인용 불일치 {lp.name}:{i} → {slug}: ⟦{q[:50]}…⟧')

# ①-b 배운 곳이 비었거나 없는 교훈
for lp in lesson_pages:
    tx = lp.read_text(encoding='utf-8')
    sec = tx.split('## 배운 곳', 1)[1].split('\n## ', 1)[0] if '## 배운 곳' in tx else ''
    if not re.search(r'^\s*-\s*\[\[', sec, re.M): fails.append(f'배운 곳 없음 {lp.name}')

# ② 목록 무결성
LINK1 = re.compile(r'^\s*-\s*\[\[([^\]|#]+)')
seen = {}
for lf in [root / 'lessons.md'] + (sorted(lessons_dir.glob('_*.md')) if lessons_dir.exists() else []):
    if not lf.exists(): continue
    for l in lf.read_text(encoding='utf-8').split('\n'):
        m = LINK1.match(l)
        if m and not m.group(1).startswith('_'):
            s = m.group(1).strip(); seen[s] = seen.get(s, 0) + 1
lessons = {p.stem for p in lesson_pages}
fails += [f'교훈 목록에 없음 [[{s}]]' for s in sorted(lessons - seen.keys())]
fails += [f'교훈 목록에 {n}번 [[{s}]]' for s, n in sorted(seen.items()) if n > 1]
fails += [f'교훈 목록에만 있음 [[{s}]]' for s in sorted(seen.keys() - lessons)]
# ②-b 교훈 subject 가 들어 있는 주제 목록의 subject 와 같나 (주제 분할 뒤 누락 방지)
if lessons_dir.exists():
    subj_of = {}
    for lf in sorted(lessons_dir.glob('_*.md')):
        tx = lf.read_text(encoding='utf-8'); m = re.search(r'^subject: *"?(.+?)"?\s*$', tx, re.M)
        for s in re.findall(r'^\s*-\s*\[\[([^\]|#]+)', tx, re.M): subj_of[s.strip()] = m.group(1).strip() if m else None
    for lp in lesson_pages:
        m = re.search(r'^subject: *"?(.+?)"?\s*$', lp.read_text(encoding='utf-8'), re.M)
        want = subj_of.get(lp.stem)
        if want and m and m.group(1).strip() != want: fails.append(f'교훈 subject 불일치 {lp.name}: {m.group(1).strip()} ≠ 목록 {want}')

# ③ frontmatter
fm_checked = 0
for p in pagelist:
    rp = p.relative_to(root)
    if rp.parts[0] in TOOL_DIRS or rp.parts[0] == 'intake': continue
    s = p.read_text(encoding='utf-8')
    if not s.startswith('---\n'):
        if p.name not in NON_PAGES: fails.append(f'frontmatter 없음 {rp}')   # §8
        continue
    if yaml is None: continue
    fm_checked += 1
    try: yaml.safe_load(s.split('---', 2)[1])
    except Exception as e: fails.append(f'frontmatter {p.relative_to(root)} | {str(e).splitlines()[0]}')
if lessons_dir.exists():
    fails += [f'목록 파일 frontmatter 없음 {p.name}' for p in sorted(lessons_dir.glob('_*.md')) if not p.read_text(encoding='utf-8').startswith('---\n')]

# ④ 끊긴 링크 (log.md 는 과거 기록이라 제외)
WL = re.compile(r'\[\[([^\]|#]+)')
dead = {}
for p in pagelist:
    rp = p.relative_to(root)
    if str(rp) in ('log.md', 'CLAUDE.md') or rp.parts[0] in ('intake',) + TOOL_DIRS: continue
    body = re.sub(r'```.*?```', '', p.read_text(encoding='utf-8'), flags=re.S)   # 코드 블록 안 예시는 링크가 아니다
    body = re.sub(r'`[^`\n]*`', '', body)
    for m in WL.finditer(body):
        t = m.group(1).strip()
        if not t: continue
        base = nfc(t.split('/')[-1])
        if base in names or base + '.md' in names or pathlib.Path(base).stem in names: continue
        dead.setdefault(f'{rp}', set()).add(t)
for f, ts in sorted(dead.items()):
    fails.append(f'끊긴 링크 {f}: ' + ', '.join(sorted(ts)[:5]) + (' …' if len(ts) > 5 else ''))

# 경고 (실패 아님): STATUS 길이 상한 (§5.2.1) — 본문만 센다. frontmatter 의 sources 목록은
# 스냅샷 수만큼 자라서 줄 수에 넣으면 「통째로 읽히는 한 장」과 무관하게 넘는다.
warns, status_over = [], []
for p in sorted(root.glob('projects/*/*status*.md')):
    tx = p.read_text(encoding='utf-8')
    body = tx.split('---', 2)[2] if tx.startswith('---\n') else tx
    body = body.strip('\n'); n_lines, n_chars = len(body.split('\n')), len(body)
    if n_lines > 80 or n_chars > 8000:
        status_over.append(f'{p.relative_to(root)} (본문 {n_lines}줄 · {n_chars:,}자)')
        warns.append(f'STATUS 본문 {n_lines}줄 · {n_chars:,}자 (상한 80줄 · 8,000자): {p.relative_to(root)}')

# --status-over: 넘친 STATUS 만 한 줄씩 찍고 끝낸다. ingest 스크립트가 이걸 받아 그 런의 프롬프트에
# 축약 지시로 넣는다 — 경고가 로그에만 쌓이면 다음 ingest 는 못 보고 계속 덧붙인다. 잼은 여기 한 곳.
if '--status-over' in sys.argv:
    for s in status_over: print(s)
    sys.exit(0)

split = lessons_dir.exists() and any(lessons_dir.glob('_*.md'))
print(f'[wiki-verify] 인용 {q_ok} 통과 · 교훈 {len(lessons)} ({"분할됨" if split else "한 장"}) · '
      f'frontmatter {fm_checked if yaml else "검사 못 함(yaml 없음)"} · 실패 {len(fails)}')
for f in fails: print('  ✗', f)
for w in warns: print('  △', w)
if yaml is None: print('  ⚠️ yaml 모듈이 없어 frontmatter 파싱 검사를 건너뛰었다 — 통과가 아니다')
sys.exit(1 if fails else (2 if yaml is None else 0))
