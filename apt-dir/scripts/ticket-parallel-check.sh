#!/usr/bin/env bash
# ticket-parallel-check.sh —— 并行派单前的静态检查：`[P]` 标记必须带不重叠的改动面。
#
# 为什么需要：并发度现在靠 dm 临场判断，判错要到评审才发现两个 de 改了同一文件。
# 代价实例：多个 worktree 同时改同一门脚本，合流时才发现冲突，只能回退重排。
# 参照 spec-kit 的 `- [ ] T001 [P] [US1]`：把"可并行"从口头经验变成**记号**。
#
# 能力边界：只看**静态声明**（parallel + touches），不看运行时文件占用
#   （那是 file-claim.sh 的事）；也不判断"该不该并行"，只判断"声明有没有自相矛盾"。
#   未写 front-matter 的旧票一律按**串行**处理，不报错（保持兼容）。
#
# 用法：bash ticket-parallel-check.sh [--root DIR] [--batch PREFIX] [--json]
#   --batch 只查某一批（按票号 '.' 前的 SPEC 号，如 089）；缺省查全部，按 SPEC 分组
# 退出码：0=无冲突；1=有冲突（OVERLAP / NO-SCOPE）；2=用法错；4=票目目录不存在
set -u

ROOT=""; BATCH=""; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2 ;;
    --batch) BATCH="${2:-}"; shift 2 ;;
    --json) JSON=1; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done

if [ -z "$ROOT" ]; then
  SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
  # shellcheck disable=SC1091
  . "$SELF_DIR/lib-apt.sh"
  ROOT="$(apt_root)"
fi
TDIR="$ROOT/docs/dev/tickets"
[ -d "$TDIR" ] || { echo "票目目录不存在：$TDIR" >&2; exit 4; }

ROOT="$ROOT" BATCH="$BATCH" JSON="$JSON" python3 - <<'PY'
import os,re,sys,glob,json
root=os.environ['ROOT']; batch=os.environ['BATCH']; as_json=os.environ['JSON']=='1'
tdir=os.path.join(root,'docs/dev/tickets')

def parse(p):
    """返回 (parallel|None, [touches])；parallel=None 表示旧票（按串行处理）。"""
    txt=open(p,encoding='utf-8',errors='replace').read()
    m=re.match(r'^---\s*\n(.*?)\n---\s*\n', txt, re.S)
    seg = m.group(1) if m else '\n'.join(txt.split('\n')[:40])
    lines=seg.split('\n')
    par=None; touches=[]; in_touches=False
    i=0
    while i < len(lines):
        s=lines[i].strip()
        t=s.lstrip('-*').strip()
        if t.startswith('parallel:'):
            par=(t.split(':',1)[1].strip().strip('"\'').lower()=='true')
            in_touches=False
        elif t.startswith('touches:'):
            v=t.split(':',1)[1].strip()
            if v.startswith('['):
                touches=[x.strip().strip('"\'') for x in v.strip('[]').split(',') if x.strip()]
                in_touches=False
            else:
                touches=[]; in_touches=True
        elif in_touches:
            if s.startswith('-'):
                item=s[1:].strip().strip('"\'')
                if item: touches.append(item)
            elif s:
                in_touches=False      # 列表结束（遇到下一个非列表行）
        i+=1
    return par, touches

def ids(name):
    """返回 (票号, SPEC 序号)。新格式 {seq}.tck{NN}-…；spc{seq}.tck{NN} 与 {seq}.{NN}-ticket 仅作兼容。"""
    m=re.match(r'^(?:spc)?(\d+)\.tck(\d+)', name)
    if m:
        return f"{m.group(1)}.tck{m.group(2)}", m.group(1)
    m=re.match(r'^(\d+)(?:\.(\d+))?', name)
    if m:
        return m.group(0), m.group(1)
    return name.split('-')[0], None

b=re.sub(r'^spc','',batch) if batch else ''
rows=[]
for p in sorted(glob.glob(os.path.join(tdir,'*.md'))):
    name=os.path.basename(p)
    tid,spec=ids(name)
    par,touches=parse(p)
    if par is None: continue          # 旧票：按串行处理，不参与检查
    if b and spec != b: continue
    rows.append({'id':tid,'file':name,'batch':spec,'parallel':par,'touches':touches})

def overlap(a,b):
    for x in a:
        for y in b:
            if x==y or x.startswith(y) or y.startswith(x):
                return f"{x} ∩ {y}"
    return None

defects=[]
# NO-SCOPE：声明可并行却没有改动面 ⇒ 等于没有约束
for r in rows:
    if r['parallel'] and not r['touches']:
        defects.append({'code':'PARALLEL-NO-SCOPE','id':r['id'],'file':r['file'],'detail':'parallel: true 但 touches 为空'})
# OVERLAP：同批两票都并行且改动面相交
for i in range(len(rows)):
    for j in range(i+1,len(rows)):
        a,b=rows[i],rows[j]
        if a['batch']!=b['batch']: continue
        if not (a['parallel'] and b['parallel']): continue
        ov=overlap(a['touches'],b['touches'])
        if ov:
            defects.append({'code':'PARALLEL-OVERLAP','id':f"{a['id']} ∩ {b['id']}",'file':f"{a['file']} + {b['file']}",'detail':ov})

if as_json:
    print(json.dumps({'checked':len(rows),'defects':defects,'ok':not defects},ensure_ascii=False))
else:
    print(f"检查票数（有 parallel 声明）：{len(rows)}")
    if defects:
        for d in defects:
            print(f"{d['code']}: {d['id']} ← {d['file']}  {d['detail']}")
        print(f"PARALLEL CHECK FAIL：{len(defects)} 条缺陷")
    else:
        print("PARALLEL CHECK OK：声明自洽，可并行派发")
sys.exit(1 if defects else 0)
PY
