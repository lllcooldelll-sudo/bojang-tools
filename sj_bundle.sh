#!/bin/bash
# 신정원 30초 번들: bash sj_bundle.sh <양식.xlsx> <PDF>  — 스크립트 4개를 풀고 바로 실행 (zip 불필요)
# VER=20261127e
set -e; W=/home/claude/t; mkdir -p $W; cd $W
cat > sj_parse.py <<'__EOF_sj_parse__'
"""신정원(A형) 보장분석 PDF -> 고객_data.py 자동 생성 (sj_bojang_excel.py 입력)"""
import re, subprocess, sys, pprint

pdf, out = sys.argv[1], sys.argv[2]
T = subprocess.run(['pdftotext', '-layout', pdf, '-'], capture_output=True, text=True).stdout
num = lambda s: int(s.replace(',', '').replace('원', '') or 0)

m = re.search(r'(\S+)\((\d+)세, (남자|여자)\) 님의 전체', T)
NAME, AGE, SEX = m.group(1), int(m.group(2)), m.group(3)[0]
DATE = re.search(r'분석일자\s+(\d{4}-\d{2}-\d{2})', T).group(1)
prem_tot = num(re.search(r'([\d,]+)원\s+납입완료', T).group(1)) if re.search(r'([\d,]+)원\s+납입완료', T) else None
TOT = {'premium': num(re.search(r'\n\s+\d+건\s+([\d,]+)원', T).group(1)),
       'due': num(re.search(r'납입예정\s+([\d,]+)원', T).group(1)),
       'paid': num(re.search(r'납입완료\s+([\d,]+)원', T).group(1))}

G1, G2, N3, N4, CK, U6 = '갱신형(①)', '갱신형(②실손)', '비갱신(③)', '비갱신(④)', '확인 필요(담보명 잘림)', '확인 필요(⑥)'
NT = '비갱신(납입=보험기간)'

# 신정원 담보명 -> 행
CAT = {'질병사망': '질병사망', '유병자질병사망': '일반사망', '상해사망': '상해/재해사망', '유병자상해사망': '상해/재해사망',
       '질병후유장해': '질병장해', '상해후유장해': '상해/재해장해', '암진단': '일반암진단', '유병자암진단': '일반암진단',
       '고액암진단': '고액암진단', '소액암진단': '소액암진단', '뇌혈관질환진단': '뇌혈관질환 진단', '뇌졸중진단': '뇌경색(뇌졸중)진단',
       '뇌출혈진단': '뇌출혈 진단', '급성심근경색진단': '급성심근경색', '허혈성심장질환진단': '허혈성심질환 진단',
       '질병수술': '질병수술', '유병자질병수술': '질병수술', '상해수술': '재해/상해수술', '암수술': '암수술', '뇌혈관질환수술': '2대질환 수술',
       '허혈성심장질환수술': '2대질환 수술', '질병종수술': '5종수술', '질병입원일당': '질병 입원 일당',
       '상해입원일당': '재해/상해 입원 일당', '암입원일당': '암 입원 일당',
       '질병간호·간병통합서비스사용일당': '간호간병 통합', '상해간호·간병통합서비스사용일당': '간호간병 통합'}
# 회사 담보명 키워드 (먼저 검사)
KW = [('카티', '비고'), ('CAR-T', '비고'), ('표적치매', '비고'), ('치매약물', '비고'), ('암주요치료', '비고'), ('표적', '표적항암치료'), ('면역항암', '면역항암치료'), ('양성자', '양성자치료'), ('중입자', '중입자치료'),
      ('세기조절', '항암세기조절치료'), ('항암방사선', '방사선치료'), ('항암약물', '항암치료'), ('로봇암', '로봇암수술'), ('암로봇', '로봇암수술'),
      ('주요치료', '2대질환 주요치료'), ('복합재가', '재가급여'), ('경증재가', '경증재가급여'), ('재가급여', '재가급여'),
      ('요양병원간병', '요양병원 간병'), ('간병인', '일반병원 간병'), ('(1종)', '1종수술'), ('(3종)', '3종수술'), ('(5종)', '5종수술'),
      ('교통사고처리지원', '운전자보험')]
CI_SET = {'뇌졸중진단', '급성심근경색진단', '암진단', '특정질병진단', '중대화상진단', '특정질병수술'}

_bl = re.split(r'님의 상품별 보장내용', T)[1:]
blocks, _seen = [], {}
for _b in _bl:  # 여러 쪽에 걸친 같은 계약 합치기
    _L = _b.split('\n'); _i = next(k for k, x in enumerate(_L) if '가입일자' in x)
    _h = [x.strip() for x in _L[_i + 1:_i + 6] if x.strip()]
    _k = (_h[0], _h[1], re.search(r'가입일자 : (\S+)', _b).group(1))
    _n1 = next((int(mm.group(1)) for x in _L[_i:] for mm in [re.match(r'\s{0,3}(\d{1,3})\s{2,}\S', x)] if mm), 1)
    if _k in _seen and _n1 != 1:
        blocks[_seen[_k]] += '\n' + '\n'.join(_L[_i + 1:])
    else:
        _seen[_k] = len(blocks); blocks.append(_b)
CONTRACTS, RENEW = [], []
for b in blocks:
    L = [x for x in b.split('\n')]
    i = next(k for k, x in enumerate(L) if '가입일자' in x)
    hdr = [x.strip() for x in L[i + 1:i + 6] if x.strip()]
    company, product = hdr[0], hdr[1]
    start = re.search(r'가입일자 : (\S+)', b).group(1)
    per = re.search(r'보험기간\s+(\S+) ~ (\S+)', b)
    end = per.group(2).replace('.', '-')
    pm = re.search(r'월납 / (\d+)년 / 『(\d+)/(\d+)』', b)
    prem = re.search(r'월납보험료\s+([\d,]+)원', b)
    is_sil = '실손' in product
    prod_g = '갱신형' in product and not is_sil
    rows = []
    for x in L:
        mm = re.match(r'\s{0,3}(\d{1,3})\s{2,}(.+?)\s{2,}(?:(\S.*?)\s{2,})?([\d,.]+)\s*$', x)
        if mm:
            rows.append((int(mm.group(1)), mm.group(2).strip(), (mm.group(3) or '(신정원 분류 없음)').strip(), float(mm.group(4).replace(',', ''))))
    rows = [(n, a, c, int(v) if v == int(v) else v) for n, a, c, v in rows]
    main_life = any(k in product for k in ('종신', '연금'))
    any_g = any('갱신' in a for _, a, _, _ in rows)
    # CI 판정: 같은 금액 진단 3개 이상이 CI_SET에 들면 CI
    ci_amt = {}
    for n, a, c, v in rows:
        if c in CI_SET and '갱신' not in a:
            ci_amt[v] = ci_amt.get(v, 0) + 1
    ci_v = next((v for v, k in ci_amt.items() if k >= 3 and any(('중대' in a or 'CI' in a) and v2 == v for _, a, _, v2 in rows)), None)
    death = {c: v for n, a, c, v in rows if c in ('질병사망', '유병자질병사망') and '질병' not in a}
    cov, extra = [], {}
    for n, a, c, v in rows:
        memo, row = '', None
        cut = a.count('(') > a.count(')') or a.startswith(')') or len(a) >= 30
        if is_sil and any(k in a for k in ('비급여', 'MRI', '도수', '주사')) and '의료비' not in a:
            cov.append((n, a, c, v, '비고', '', G2)); continue
        if is_sil and '의료비' in a or '처방' in a:
            row = '비고'
            if '입원' in a:
                if '질병' in a: extra['질병 입원'] = v
                if '상해' in a: extra['상해/재해 입원'] = v
                if '상해' not in a and '질병' not in a: extra['질병 입원'] = extra['상해/재해 입원'] = v
            elif '외래' in a or '처방' in a or '통원' in a:
                for k in ([('질병 통원')] if '질병' in a and '상해' not in a else []) + ([('상해/재해 통원')] if '상해' in a and '질병' not in a else []) or ['질병 통원', '상해/재해 통원']:
                    extra[k] = extra.get(k, 0) + v
            elif '의료비' in a:
                for k in (['질병 입원'] if '질병' in a else []) + (['상해/재해 입원'] if '상해' in a else []):
                    extra[k] = v
                memo = '입원·통원 한 줄 표기 – 통원 한도 증권 확인'
            rn = G2
        else:
            if ci_v is not None and c in CI_SET and v == ci_v and '갱신' not in a:
                row, memo = '중대질환 진단', 'CI(중대한 질병) – 일반 진단금 아님, 같은 담보라 최대값. 사망보험금 선지급 여부 확인'
            elif c in ('상해사망', '유병자상해사망') and death and v in death.values():
                row, memo = '비고', '위 일반사망과 같은 사망보험금으로 보임(따로 더하지 않음)'
            else:
                row = next((r for k, r in KW if k in a), None) or CAT.get(c, '비고')
                if c in ('질병사망', '유병자질병사망') and '일반사망' in a:
                    row = '일반사망'
                if '치매' in a and row in ('표적항암치료', '면역항암치료', '항암치료', '방사선치료'):
                    row = '비고'
                if row == '2대질환 주요치료' and any(k in a for k in ('상급종합', '중환자실')):
                    row, memo = '비고', '심뇌 주요치료 추가분(상급종합/중환자실) – 기본 행과 별도'
                if '간병인' in a and c not in ('간병인지원질병입원일당', '간병인지원상해입원일당'):  # 간병인사용일당 세부 등급
                    if c in CAT and CAT[c] == '간호간병 통합':
                        row = '간호간병 통합'
                    elif '요양병원및의원)' in a:
                        row = '요양병원 간병'
                    else:
                        row, memo = '비고', '간병인사용일당 병원 등급별 추가분 – 증권 확인'
                if c in ('질병종수술', '상해종수술'):  # '_1종' 끝 또는 '(1종,' 형태 모두 (20261127e DB 1-5종수술비)
                    _jm = re.search(r'[(_](\d)종', a)
                    if _jm and _jm.group(1) in '135':
                        row = _jm.group(1) + '종수술'
                    elif _jm:
                        row, memo = '비고', '2·4종은 양식 행 없음(기준 메모 참고)'
                if '로봇' in a and row in ('암수술', '비고', '로봇암수술'):  # 다빈치로봇 암수술비 = 로봇암, 특정질환로봇 = 비고
                    row = '로봇암수술' if '암' in a else '비고'
                    if row == '비고': memo = '특정질환 로봇수술 – 암 로봇수술 아님'
                if '혈전용해' in a:
                    memo = '혈전용해치료(뇌졸중·심장) – 심뇌 주요치료비와 별개'
                if '카티' in a or 'CAR-T' in a:
                    memo = 'CAR-T 항암약물 허가치료 – 일부 혈액암 한정, 일반 항암치료 아님'
                if '무보험차' in a or '다른 자동차' in a:
                    memo = '자동차보험 담보로 보임 – 개인 보장 아님'
                if c == '기타수술' and row == '비고':
                    memo = '어떤 수술인지 증권 확인'
                if c == '기타인보험(정액)담보' and row == '비고':
                    memo = '내용 증권 확인'
                if any(k in a for k in ('표적치매', '치매약물')):
                    memo = '치매 치료비 – 표적항암 아님'
                if '암주요치료' in a:
                    memo = '암주요치료비 – 상급종합병원·국립암센터 한정 여부 확인(수술·항암약물·방사선)'
            if prod_g or re.search(r'\(갱(신형?)?$', a):
                rn = G1
            elif '갱신' in a and not a.startswith(')'):
                rn = G1
            elif cut:
                rn, memo = CK, (memo + ' 담보명 잘림 – 갱신 여부 증권 확인').strip()
            elif '갱신' in a:
                rn = G1
            elif main_life:
                rn = N3 if a.startswith(product[:6]) or not any_g else N4
            elif any_g:
                rn = N4
            elif pm and per and int(pm.group(1)) == int(end[:4]) - int(start[:4]):
                rn = NT
            else:
                rn = U6
        _cy = re.search(r'(\d+)년갱신', a)
        if _cy and rn.startswith('갱신형'):
            _y = int(start[:4])
            while f"{_y}{start[4:]}" <= DATE: _y += int(_cy.group(1))
            memo = (memo + f' {_cy.group(1)}년 갱신 – 다음 갱신 {_y}.{start[5:7]}(약 {_y - (int(DATE[:4]) - AGE)}세)').strip()
        cov.append((n, a, c, v, row, memo, rn))
        if row == '방사선치료' and '약물' in a and '세기' not in a and '양성자' not in a:
            cov.append((n, a, c, v, '항암치료', '방사선·약물 통합 담보 – 항암치료 행에도 같은 금액 표시(한 번만 지급)', rn))
    rns = {x[6] for x in cov}
    if is_sil and G2 in rns:
        rs, rlong = '갱신형(실손)', '갱신형(②)'
    elif rns and rns <= {G1, CK} and G1 in rns:
        rs, rlong = '갱신형', ('갱신형(상품명)' if prod_g else '갱신형(①' + (', 잘린 담보 증권 확인' if CK in rns else '') + ')')
    elif any(r.startswith('갱신형') for r in rns):
        rs, rlong = '혼합', '혼합(①' + ('③' if N3 in rns else '④') + ')'
    elif U6 in rns or CK in rns:
        rs, rlong = '확인 필요', '확인 필요(⑥)'
    else:
        rs, rlong = '비갱신', '비갱신(③)' if N3 in rns else '비갱신'
    paid_n, total_n = (int(pm.group(2)), int(pm.group(3))) if pm else (None, None)
    c = dict(company=company, product=product, short=product[:14], start=start, end=end,
             premium=num(prem.group(1)) if prem else 0, prem_missing=not prem, pay_years=int(pm.group(1)) if pm else None,
             paid_n=paid_n, total_n=total_n, renew=rlong, renew_short=rs,
             status='납입완료' if pm and paid_n == total_n else '유지', cov=cov)
    if extra:
        c['extra_amounts'] = extra
    CONTRACTS.append(c)
    by = int(DATE[:4]) - AGE
    mat = '종신' if end.startswith('9999') else f'{end[:7].replace("-", ".")} (약 {int(end[:4]) - by}세)'
    RENEW.append((len(CONTRACTS), company, product[:20], rlong,
                  ' · '.join(f'{x[2] if x[2] != "(신정원 분류 없음)" else x[1]} {x[3]:,}' for x in cov if x[6].startswith('갱신형'))[:120] or '-',
                  ('전 담보 (갱신 표시 없음)' if all(x[6] == U6 for x in cov) else ' · '.join(x[1][:20] for x in cov if x[6] in (CK, U6))[:100]) or '-', mat, ''))

SIL = {'실손보험(질병입원)': '질병 입원', '실손보험(질병통원)': '질병 통원', '실손보험(상해입원)': '상해/재해 입원', '실손보험(상해통원)': '상해/재해 통원'}
# 주의: 요약표(계약별 보장내용) 열 순서는 계약 순서와 다르고, 같은 표가 여러 쪽 반복됨 -> zip 금지
SILC = [c for c in CONTRACTS if '실손' in c['product'] and any('의료비' in x[1] for x in c['cov'])]
for c in CONTRACTS:
    if '실손' in c['product'] and c not in SILC:
        c['sil_rider'] = True  # 실손 상품코드지만 의료비 없음(배상책임 등 부속)
for k, row in SIL.items():
    mm = re.search(re.escape(k) + r'\)?\s+([\d,]+)\s+([\d,]+)\s+(?:충분|부족|미가입)', T)
    if mm and len(SILC) == 1:
        SILC[0].setdefault('extra_amounts', {})[row] = num(mm.group(2))
for c in CONTRACTS:
    by = int(DATE[:4]) - AGE
    age_end = int(c['end'][:4]) - by
    if '실손' in c['product'] and not c.get('sil_rider'):
        if '단체' in c['product']:
            c['extra_note'] = f"단체보험 – {c['end'].replace('-', '.')} 만기(갱신·재직 여부 확인). 개인 실손과 중복 → 비례보상"
        elif c['start'] < '2009-10-01':
            c['extra_note'] = f"{c['start'][:7].replace('-', '.')} 가입(표준화 이전) 구형 실손 – 통원 한도 증권 확인"
    elif c['renew_short'] == '확인 필요' and c['pay_years'] and c['end'].startswith('9999'):
        c['extra_note'] = f"갱신 표시 없음·종신·{c['pay_years']}년납 → 비갱신으로 보임, 증권 확인"
    elif c['renew_short'] == '확인 필요' and c['pay_years'] and c['pay_years'] == int(c['end'][:4]) - int(c['start'][:4]):
        c['extra_note'] = f"납입=보험기간 {c['pay_years']}년(비갱신으로 보임) · 담보명 잘린 특약만 갱신 여부 확인" + (f" / {c['end'][:4]}년(약 {age_end}세) 만기" if age_end <= 80 else '')
    elif c['renew_short'] == '확인 필요' and c['pay_years']:
        c['extra_note'] = f"갱신 표시 없음·납입{c['pay_years']}년≠보험기간{int(c['end'][:4]) - int(c['start'][:4])}년 → 증권 확인"
        if age_end <= 80:
            c['extra_note'] += f" / {c['end'][:4]}년(약 {age_end}세) 만기"

SUMMARY = {}
for lab in ('소액암', '뇌혈관질환', '허혈성심장질환', '간호간병통합(질병)', '실손보험(질병입원)', '실손보험(질병통원)', '실손보험(상해입원)', '실손보험(상해통원)'):
    mm = re.search(re.escape(lab) + r'\s+([\d,]+)\s+([\d,]+)\s+(?:충분|부족|미가입)', T)
    if mm: SUMMARY[lab] = num(mm.group(2))
prem = sum(c['premium'] for c in CONTRACTS if c['paid_n'] and c['paid_n'] < c['total_n'])
paid = sum(c['premium'] * c['paid_n'] for c in CONTRACTS if c['paid_n'])
due = sum(c['premium'] * (c['total_n'] - c['paid_n']) for c in CONTRACTS if c['paid_n'])
print('대조', 'OK' if (prem, paid, due) == (TOT['premium'], TOT['paid'], TOT['due']) else 'NG', (prem, paid, due), TOT)
with open(out, 'w') as f:
    f.write('# sj_parse.py 자동 생성 – 확인 메모 줄 검수 후 사용\n')
    for k, v in dict(NAME=NAME, AGE=AGE, SEX=SEX, DATE=DATE, TOT=TOT, SUMMARY=SUMMARY, G1=G1, G2=G2, N3=N3, N4=N4, CK=CK, U6=U6, NT=NT).items():
        f.write(f'{k} = {v!r}\n')
    f.write('CONTRACTS = ' + pprint.pformat(CONTRACTS, width=160, sort_dicts=False) + '\n')
    f.write('RENEW_TABLE = ' + pprint.pformat(RENEW, width=160) + '\n')
for i, c in enumerate(CONTRACTS, 1):
    print(i, c['company'], c['product'][:24], c['renew_short'], len(c['cov']), '담보', c.get('extra_amounts', ''))
    for x in c['cov']:
        if x[5] or x[4] == '비고':
            print('   ', x[1][:28], x[2], x[3], '->', x[4], '|', x[5][:40], x[6])
__EOF_sj_parse__
cat > sj_brief.py <<'__EOF_sj_brief__'
"""고객_data.py -> 잘 든/못 든 보험 브리핑 초안 (v3.8 형식). 사용: python3 sj_brief.py 고객_data.py"""
import sys, importlib.util
sp = importlib.util.spec_from_file_location('d', sys.argv[1]); D = importlib.util.module_from_spec(sp); sp.loader.exec_module(D)
MAX = {'2대질환 주요치료', '2대질환 수술', '질병수술', '재해/상해수술', '일반병원 간병', '요양병원 간병', '간호간병 통합',
       '질병 입원 일당', '재해/상해 입원 일당', '재가급여', '경증재가급여', '운전자보험', '상해/재해 입원', '상해/재해 통원', '질병 입원', '질병 통원'}
BASE = {'일반사망': 10000, '일반암진단': 5000, '항암치료': 5000, '방사선치료': 5000, '표적항암치료': 5000, '면역항암치료': 5000,
        '로봇암수술': 3000, '뇌혈관질환 진단': 2000, '허혈성심질환 진단': 2000, '2대질환 주요치료': 2000, '1종수술': 10,
        '3종수술': 100, '5종수술': 1000, '일반병원 간병': 20, '간호간병 통합': 5, '재가급여': 100}
W = {'일반암진단': 1.5, '항암치료': 1.5, '방사선치료': 1.5, '표적항암치료': 1.3, '면역항암치료': 1.3, '2대질환 주요치료': 1.3,
     '뇌혈관질환 진단': 1.2, '허혈성심질환 진단': 1.2, '1종수술': 1.1}
HEAVY = set(W) - {'1종수술'}
CURE = {'항암치료', '방사선치료', '표적항암치료', '면역항암치료', '2대질환 주요치료', '로봇암수술'}
DIS = {'일반암진단', '뇌혈관질환 진단', '허혈성심질환 진단', '뇌경색(뇌졸중)진단', '급성심근경색', '일반병원 간병', '재가급여'}
DIS2 = {'질병사망', '일반사망', '2대질환 수술', '간호간병 통합', '요양병원 간병', '질병수술', '1종수술', '3종수술', '암수술', '질병 입원 일당'}  # 사고 위주 판정에서 질병 보장으로 침
by = int(D.DATE[:4]) - D.AGE
man = lambda v: f'{v / 10000:.1f}'.rstrip('0').rstrip('.')


def am(c):
    a = {}
    for no, nm, cat, amt, row, memo, rn in c['cov']:
        if row == '비고': continue
        a[row] = max(a.get(row, 0), amt) if row in MAX else a.get(row, 0) + amt
    a.update(c.get('extra_amounts', {}))
    return a


tot = {}
keep, good, bad, chk, drv = [], [], [], [], []
for c in D.CONTRACTS:
    a = am(c)
    for k, v in a.items():
        tot[k] = max(tot.get(k, 0), v) if k in MAX else tot.get(k, 0) + v
    end_age = 999 if c['end'].startswith('9999') else int(c['end'][:4]) - by
    endtxt = '종신' if end_age == 999 else f"{c['end'][:4]}년(약 {end_age}세) 만기"
    head = f"{c['company'].replace('해상보험', '').replace('보험', '')} {c['product'][:22]}" + (f" · 월 {man(c['premium'])}만" if c['premium'] else '')
    if c.get('sil_rider'):
        chk.append(f"- {head} – 실손 상품코드로 따로 잡힌 부속 계약(의료비 아님): " + ' · '.join(f"{x[1].replace('담보', '')} {x[3]:,}" for x in c['cov']) + " · 갱신 여부 증권 확인")
        continue
    if '실손' in c['product']:
        keep.append(f"- {head} (갱신형, {endtxt}) – 질병입원 {a.get('질병 입원', 0):,} / 질병통원 {a.get('질병 통원', 0):,} / 상해입원 {a.get('상해/재해 입원', 0):,} / 상해통원 {a.get('상해/재해 통원', 0):,}" + (f" · {c['extra_note']}" if c.get('extra_note') else ''))
        continue
    renewed = c['renew_short'] in ('혼합', '갱신형')
    pr = c['paid_n'] / c['total_n'] if c['paid_n'] else 0
    heavy = [k for k in HEAVY if a.get(k, 0) > BASE[k] * 0.5]
    cure = [k for k in CURE if a.get(k)]
    pts = [(c['renew_short'] == '비갱신' and end_age >= 90), bool(heavy), bool(cure), pr >= 0.8]
    sick = sum(v for k, v in a.items() if k in DIS)
    acc = a.get('상해/재해사망', 0) + a.get('상해/재해장해', 0)
    bads = []
    if renewed: bads.append('갱신 특약 포함(갱신형 담보 확인)')
    if end_age <= 80 and sick: bads.append(f'{endtxt} – 암·뇌·심 보장도 함께 끝남')
    items0 = [k for k in BASE if a.get(k)]
    if '연금' in c['product']:
        bads.append('연금(저축성) – 보장 공백을 메우지 않음')
    elif '종신' in c['product'] and not sick and not cure:
        bads.append(f"사망보장 위주(일반사망 {a.get('일반사망', 0):,}) – 저축·환급 성격")
    elif acc > 3 * max(sick, 1) and not heavy and not any(a.get(k) for k in DIS2): bads.append('사고(상해) 보장 위주')
    def lab(k):  # 종수술 행은 질병/상해 나눠 표기
        if k not in ('1종수술', '3종수술', '5종수술'): return f"{k} {a[k]:,}"
        s = sum(x[3] for x in c['cov'] if x[4] == k and '상해' not in x[1])
        j = sum(x[3] for x in c['cov'] if x[4] == k and '상해' in x[1])
        return f"{k}(질병 {s:,} / 상해 {j:,})" if s and j else f"{k}({'상해' if j else '질병'}) {s or j:,}"
    giv = sum(x[3] for x in c['cov'] if '급여치료지원' in x[1])
    if giv:
        bads = [x for x in bads if x != '사고(상해) 보장 위주']
    cyc = sorted({x[5].split('다음 갱신 ')[1] for x in c['cov'] if '다음 갱신 ' in x[5]})
    if cyc: bads = [('치료비 등 갱신 특약 다음 갱신 ' + ', '.join(cyc)) if x.startswith('갱신 특약') else x for x in bads]
    if c['renew_short'] == '갱신형': bads = [('갱신형' + (' – 이 때 갱신/만기' if end_age <= 80 else ' – 갱신 주기 증권 확인')) if x.startswith('갱신 특약') else x for x in bads]
    if '운전자' in c['product']: drv.append(c)
    items = ' · '.join(lab(k) for k in ['일반사망', '질병사망', '일반암진단', '항암치료', '방사선치료', '표적항암치료', '면역항암치료', '2대질환 주요치료', '뇌혈관질환 진단', '허혈성심질환 진단', '뇌경색(뇌졸중)진단', '급성심근경색', '2대질환 수술', '1종수술', '3종수술', '5종수술', '일반병원 간병', '간호간병 통합', '요양병원 간병', '재가급여', '경증재가급여', '운전자보험'] if a.get(k))
    if giv: items = (items + ' · ' if items else '') + f"상해·질병 급여치료지원금(구간별 정액, 최대 {giv:,})"
    line = f"- {head} – {endtxt}, 납입 {pr:.0%}{'(완납)' if pr >= 1 else ''}" + (f" · {items}" if items else '')
    if bads and c['renew_short'] == '혼합' and bool(heavy) and bool(cure) and end_age >= 90:  # v3.8: 내용은 좋은데 갱신이 아쉬움
        good.append(line + ' · 내용은 좋은데 ' + ' / '.join(bads) + ' 아쉬움')
    elif bads:
        bad.append(line + ' · ' + ' / '.join(bads))
    elif sum(pts) >= 2:
        good.append(line)
    else:
        chk.append(line)
    for x in c['cov']:
        if x[5] and any(k in x[5] for k in ('표적항암 아님', '암주요치료비', 'CAR-T', '자동차보험')):
            chk.append(f"- {head} – {x[1].replace('담보', '')} {x[3]:,}: {x[5]}")
    if c['renew_short'] == '확인 필요':
        chk.append(f"- {head} – {c.get('extra_note', '갱신 근거 ⑥ – 증권 확인')}")
if len(drv) >= 2:
    bad.append(f"- 운전자보험 {len(drv)}건 중복 – " + ' · '.join(f"{c['company'][:4]} 월 {man(c['premium'])}만({c['end'][:4]}년)" for c in drv) + ' · 교통사고처리지원금·벌금·변호사비가 붙은 계약은 비고 확인')
tot['일반사망'] = tot.get('일반사망', 0) + tot.get('질병사망', 0)  # 사망 공백은 질병사망까지 합쳐 판단
gaps = sorted(((BASE[k] - tot.get(k, 0)) * W.get(k, 1), k) for k in BASE if tot.get(k, 0) < BASE[k])[::-1][:5]
T = D.TOT
SM = {'소액암': '소액암진단', '뇌혈관질환': '뇌혈관질환 진단', '허혈성심장질환': '허혈성심질환 진단', '간호간병통합(질병)': '간호간병 통합',
      '실손보험(질병입원)': '질병 입원', '실손보험(질병통원)': '질병 통원', '실손보험(상해입원)': '상해/재해 입원', '실손보험(상해통원)': '상해/재해 통원'}
ng = [f"{k} 신정원 {v:,} ≠ 엑셀 {tot.get(SM[k], 0):,}" for k, v in getattr(D, 'SUMMARY', {}).items() if v != tot.get(SM[k], 0)]
print('보장대조', 'OK' if not ng else 'NG – ' + ' / '.join(ng))
out = [f"**{D.NAME} 님 ({D.AGE}세 {D.SEX}) · 계약 {len(D.CONTRACTS)}건 · 월 {man(T['premium'])}만원**",
       f"합계: 월납 {T['premium']:,} / 납입완료 {T['paid']:,} / 납입예정 {T['due']:,}", '']
for t, L in (('✅ **꼭 지킬 보험**', keep), ('👍 **잘 든 보험**', good), ('👎 **못 든 보험 (보완·점검 대상)**', bad), ('❓ **확인 필요**', chk)):
    if L: out += [t] + L + ['']
out.append('**가장 크게 빈 곳 (가중치 × 부족분)**')
out += [f"{i}. {k} {tot.get(k, 0):,} / 기준 {BASE[k]:,}" + (f" (×{W[k]} → {s:,.0f})" if k in W else f" (부족 {s:,.0f})") for i, (s, k) in enumerate(gaps, 1)]
print('\n'.join(out))
__EOF_sj_brief__
cat > sj_bojang_excel.py <<'__EOF_sj_bojang_excel__'
"""사용: python3 sj_bojang_excel.py 양식.xlsx 고객_data.py 출력.xlsx"""
import sys, os, re, math
from copy import copy
import openpyxl
from openpyxl.styles import PatternFill, Font, Alignment, Border, Side
from openpyxl.utils import get_column_letter as L
import importlib.util
_spec = importlib.util.spec_from_file_location("cdata", sys.argv[2])
D = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(D)
NAME, AGE, SEX, DATE, CONTRACTS, RENEW_TABLE = D.NAME, D.AGE, D.SEX, D.DATE, D.CONTRACTS, D.RENEW_TABLE
CK = D.CK

ROWS = [(17, '일반사망'), (18, '상해/재해사망'), (19, '질병사망'), (20, '암사망'), (21, '질병장해'), (22, '상해/재해장해'),
    (23, '일반암진단'), (24, '고액암진단'), (25, '남녀특정암'), (26, '소액암진단'), (27, '통합암진단'),
    (28, '항암치료'), (29, '표적항암치료'), (30, '면역항암치료'), (31, '방사선치료'), (32, '항암세기조절치료'), (33, '양성자치료'), (34, '중입자치료'),
    (35, '암수술'), (36, '로봇암수술'), (37, '뇌혈관질환 진단'), (38, '뇌경색(뇌졸중)진단'), (39, '뇌출혈 진단'),
    (40, '허혈성심질환 진단'), (41, '급성심근경색'), (42, '부정맥'), (43, '2대질환 주요치료'), (44, '2대질환 수술'), (45, '2대질환 약물치료'),
    (46, '질병수술'), (47, '재해/상해수술'), (48, '1종수술'), (49, '3종수술'), (50, '5종수술'),
    (51, '질병 입원 일당'), (52, '재해/상해 입원 일당'), (53, '암 입원 일당'), (54, '일반병원 간병'), (55, '요양병원 간병'), (56, '간호간병 통합'),
    (57, '중대질환 진단'), (58, '경증치매'), (59, '중증도치매'), (60, '중증치매'),
    (61, '재가급여'), (62, '경증재가급여'), (63, '재가진단'), (64, '시설급여'), (65, '시설진단'), (66, '치아보철치료'), (67, '치아보존치료'),
    (68, '운전자보험'), (69, '상해/재해 입원'), (70, '상해/재해 통원'), (71, '질병 입원'), (72, '질병 통원')]
ROWNO = {n: r for r, n in ROWS}
NOTE_ROW = 73
MAX_ROWS = {'2대질환 주요치료', '2대질환 수술', '2대질환 약물치료', '질병수술', '재해/상해수술', '일반병원 간병', '요양병원 간병',
            '간호간병 통합', '질병 입원 일당', '재해/상해 입원 일당', '재가급여', '경증재가급여', '시설급여', '운전자보험',
            '상해/재해 입원', '상해/재해 통원', '질병 입원', '질병 통원'}
BASE = {'일반사망': 10000, '상해/재해장해': 5000, '일반암진단': 5000, '소액암진단': 1000, '항암치료': 5000, '표적항암치료': 5000,
    '면역항암치료': 5000, '방사선치료': 5000, '양성자치료': 5000, '중입자치료': 5000, '로봇암수술': 3000,
    '뇌혈관질환 진단': 2000, '허혈성심질환 진단': 2000, '2대질환 주요치료': 2000, '2대질환 수술': 2000, '2대질환 약물치료': 2000,
    '1종수술': 10, '3종수술': 100, '5종수술': 1000, '일반병원 간병': 20, '요양병원 간병': 7, '간호간병 통합': 5, '재가급여': 100,
    '상해/재해 입원': 5000, '질병 입원': 5000, '상해/재해 통원': 30, '질병 통원': 30}
BASE_NOTE = ('기준(양식 행 없음)\n2종수술 20\n4종수술 500\n상급병원 1인실 일 40\n종합병원 1인실 일 20\n'
             '181~365일 간병\n일반 15 · 요양 7 · 간호간병 5\n재가급여 월 100은 재가급여 행 기준\n(경증재가는 별도 행, 기준 미적용)'
             '\n\n■ 초록 칸 = 갱신형 담보')
ORANGE = PatternFill('solid', fgColor='FFFCE4D6'); GREY = PatternFill('solid', fgColor='FFEDEDED')
GREEN = PatternFill('solid', fgColor='FFC6EFCE'); GTXT = 'FF006100'
NUM = '_-* #,##0_-;[Red]\\-* #,##0_-;_-* "-"_-;_-@_-'


def fmt(x):
    if x >= 10000:
        a, b = divmod(int(x), 10000)
        return f'{a}억' + (f' {b:,}' if b else '')
    return f'{x:,}' if isinstance(x, int) else f'{x}'


def short(n):
    s = re.sub(r'\((간편건강고지|간편건강고?|간편건강)\)?', '', n).replace('담보', '')
    return s.strip()


def cstyle(dst, src):
    if src.has_style:
        dst.font, dst.fill, dst.border = copy(src.font), copy(src.fill), copy(src.border)
        dst.alignment, dst.number_format, dst.protection = copy(src.alignment), src.number_format, copy(src.protection)


def amounts_of(c):
    am = {}
    for no, nm, cat, amt, row, memo, rn in c['cov']:
        if row == '비고':
            continue
        if row in MAX_ROWS or '최대값' in memo:
            am[row] = max(am.get(row, 0), amt)
        else:
            am[row] = am.get(row, 0) + amt
    for k, v in c.get('extra_amounts', {}).items():
        am[k] = v
    return am


def build(tpl_path, out):
    tpl = openpyxl.load_workbook(tpl_path).worksheets[0]
    wb = openpyxl.Workbook(); ws = wb.active; ws.title = '보장분석표'
    N = len(CONTRACTS); C0 = 8; last = L(C0 + N - 1)
    src = lambda r: r if r <= 61 else (61 if r == 62 else r - 1)
    for r in range(1, 76):
        sr = src(r)
        ws.row_dimensions[r].height = tpl.row_dimensions[sr].height
        for col in range(1, 6):
            s, t = tpl.cell(sr, col), ws.cell(r, col)
            cstyle(t, s)
            if not (isinstance(s.value, str) and s.value.startswith('=')) and not (r == 62 and col < 4):
                t.value = s.value
        for i in range(N):
            cstyle(ws.cell(r, C0 + i), tpl.cell(sr, 6))
        for col in (6, 7):
            cstyle(ws.cell(r, col), tpl.cell(sr, 5))
    ws.cell(62, 4, '경증재가급여')
    for col in range(1, 6):
        ws.column_dimensions[L(col)].width = tpl.column_dimensions[L(col)].width
    ws.column_dimensions['F'].width = 30; ws.column_dimensions['G'].width = 30
    for i in range(N):
        ws.column_dimensions[L(C0 + i)].width = 50
    for m in tpl.merged_cells.ranges:
        if m.max_col <= 5 and m.min_row > 1:
            r1 = m.min_row + (1 if m.min_row > 61 else 0)
            r2 = m.max_row + (1 if m.max_row >= 61 and not (m.min_row == m.max_row == 61) else 0)
            if m.min_row == 61 and m.max_row == 62:
                r2 = 63
            ws.merge_cells(start_row=r1, start_column=m.min_col, end_row=r2, end_column=m.max_col)
    ws.merge_cells(f'A1:{last}1')
    ws['A1'] = f'{NAME} 님 보험 보장분석표 (신정원 상세담보 · {DATE})'
    ws['A4'] = f'=SUMIF(H9:{last}9,"유지",H10:{last}10)'
    ws['B4'] = f'=SUM(H15:{last}15)'
    ws['D4'] = f'=SUM(H16:{last}16)'
    for col, title in ((6, '기준금액\n(만원)'), (7, '과부족\n(합계-기준)')):
        ws.merge_cells(start_row=7, start_column=col, end_row=16, end_column=col)
        cell = ws.cell(7, col, title)
        cell.font = Font(name='Malgun Gothic', size=33, bold=True)
        cell.alignment = Alignment(horizontal='center', vertical='center', wrap_text=True)
        for r in range(7, 17):
            ws.cell(r, col).border = copy(tpl.cell(10, 6).border)
    for r in range(7, 76):
        ws.cell(r, 6).fill = ORANGE
    for i, c in enumerate(CONTRACTS):
        col = C0 + i
        lab = c['renew_short'] + (' · 보험료미표기' if c['prem_missing'] else '')
        ws.cell(6, col, lab)
        green6 = c['renew_short'] in ('갱신형(실손)', '혼합', '갱신형')
        ws.cell(6, col).font = Font(name='Malgun Gothic', size=26, bold=True, color=GTXT if green6 else 'FF375623')
        ws.cell(6, col).alignment = Alignment(horizontal='center', vertical='center', wrap_text=True)
        if green6:
            ws.cell(6, col).fill = GREEN
        ws.cell(7, col, c['company'])
        ws.cell(8, col, c['short'])
        ws.cell(8, col).font = Font(name='Malgun Gothic', size=22, bold=True, color='FFFFFFFF')
        ws.cell(8, col).alignment = Alignment(horizontal='center', vertical='center', wrap_text=True)
        ws.cell(9, col, c['status'])
        ws.cell(10, col, c['premium'] if not c['prem_missing'] else '-')
        ws.cell(11, col, c['pay_years'] or '-')
        ws.cell(12, col, c['start'].replace('-', '.'))
        ws.cell(13, col, '종신' if c['end'].startswith('9999') else c['end'].replace('-', '.'))
        if c['pay_years']:
            y, mo, dd = map(int, c['start'].split('-'))
            ws.cell(14, col, f"{y + c['pay_years']}.{mo:02d}.{dd:02d}")
            ws.cell(15, col, f"={c['premium']}*{c['paid_n']}")
            ws.cell(16, col, f"={c['premium']}*({c['total_n']}-{c['paid_n']})")
        else:
            ws.cell(14, col, '-'); ws.cell(15, col, 0); ws.cell(16, col, 0)
        am = amounts_of(c)
        for row, amt in am.items():
            ws.cell(ROWNO[row], col, amt)
        grows = {row for no, nm, cat, amt, row, memo, rn in c['cov'] if rn.startswith('갱신형') and row != '비고'}
        if c['renew_short'] == '갱신형(실손)':
            grows |= set(am)
        for row in grows:
            cell = ws.cell(ROWNO[row], col)
            if cell.value not in (None, ''):
                cell.fill = GREEN
                f0 = cell.font
                cell.font = Font(name=f0.name or 'Malgun Gothic', size=f0.size, bold=True, color=GTXT)
        notes = []
        for no, nm, cat, amt, row, memo, rn in c['cov']:
            if row == '비고' and '따로 더하지 않음' not in memo:
                notes.append(f'{short(nm)} {fmt(amt)}' + (' [갱신]' if rn.startswith('갱신형') else ''))
        for no, nm, cat, amt, row, memo, rn in c['cov']:
            if row != '비고' and any(k in memo for k in ('확인', '잘림')):
                notes.append(f'※{short(nm)[:16]}: ' + memo.split('. ')[-1].split(' – ')[-1][:26])
            if '따로 더하지 않음' in memo:
                notes.append(f'※{short(nm)} {fmt(amt)}: 일반사망과 같은 보험금으로 봄(재해 추가 여부 확인)')
        if c.get('extra_note'):
            notes.append('※' + c['extra_note'])
        if c['renew_short'] == '혼합' and any(rn == CK for *_, rn in c['cov']):
            notes.append('※담보명 잘린 특약은 갱신 표시 여부 미확인 – 증권 확인')
        if c['start'] >= '2025-11-26':
            notes.append('※최근 가입 – 면책·감액기간 증권 확인')
        ws.cell(NOTE_ROW, col, '\n'.join(dict.fromkeys(notes)))
        ws.cell(NOTE_ROW, col).alignment = Alignment(horizontal='left', vertical='top', wrap_text=True)
        ws.cell(NOTE_ROW, col).font = Font(name='Malgun Gothic', size=20)
        ws.merge_cells(start_row=NOTE_ROW, start_column=col, end_row=NOTE_ROW + 2, end_column=col)
    nl = lambda v: sum(max(1, math.ceil(len(x) / 19)) for x in str(v or '').split('\n'))
    maxlines = max([nl(ws.cell(NOTE_ROW, C0 + i).value) for i in range(N)] + [8])
    for r in (NOTE_ROW, NOTE_ROW + 1, NOTE_ROW + 2):
        ws.row_dimensions[r].height = max(136.5, maxlines * 30 / 3)
    for r, name in ROWS:
        ws.cell(r, 5, f'=SUM(H{r}:{last}{r})'); ws.cell(r, 5).number_format = NUM
        if name in BASE:
            ws.cell(r, 6, BASE[name])
            ws.cell(r, 7, f'=IF(COUNTIF(H{r}:{last}{r},"확인")>0,"확인",E{r}-F{r})')
        for col in (6, 7):
            ws.cell(r, col).number_format = NUM
            ws.cell(r, col).alignment = Alignment(horizontal='center', vertical='center')
            ws.cell(r, col).font = Font(name='Malgun Gothic', size=33, bold=(col == 7))
    ws.merge_cells('F73:G75'); ws['F73'] = BASE_NOTE
    ws['F73'].alignment = Alignment(horizontal='left', vertical='top', wrap_text=True)
    ws['F73'].font = Font(name='Malgun Gothic', size=22)
    ws.freeze_panes = 'H17'
    ws.sheet_properties.pageSetUpPr.fitToPage = True
    ws.page_setup.orientation = 'landscape'; ws.page_setup.paperSize = ws.PAPERSIZE_A4
    ws.page_setup.fitToWidth, ws.page_setup.fitToHeight = 1, 1
    ws.print_area = f'A1:{last}75'; ws.sheet_view.zoomScale = 25

    # 시트2
    w2 = wb.create_sheet('담보배치내역(신정원 상세)')
    head = ['계약', '보험사', '상품명', '계약 갱신 판정', '담보No', '회사 담보명(원문)', '신정원 담보명', '가입금액(만원)',
            '흥국표 배치', '메모', '담보 갱신 판정']
    w2.append([f'{NAME} ({AGE}세 {SEX}) · 신정원 보장분석 {DATE} · 상세 담보 전부'])
    w2['A1'].font = Font(name='Malgun Gothic', size=13, bold=True)
    w2.append(head)
    hf = PatternFill('solid', fgColor='FF363371'); thin = Side(style='thin', color='FFBFBFBF')
    for j in range(1, len(head) + 1):
        c = w2.cell(2, j)
        c.font = Font(name='Malgun Gothic', size=10, bold=True, color='FFFFFFFF'); c.fill = hf
        c.alignment = Alignment(horizontal='center', vertical='center', wrap_text=True)
    for i, c in enumerate(CONTRACTS, 1):
        for no, nm, cat, amt, row, memo, rn in c['cov']:
            w2.append([i, c['company'], c['product'], c['renew'], no, nm, cat, amt,
                       f'{row}({ROWNO[row]}행)' if row in ROWNO else '비고(73행)', memo, rn])
            rr = w2.max_row
            for j in range(1, len(head) + 1):
                cell = w2.cell(rr, j)
                cell.font = Font(name='Malgun Gothic', size=10)
                cell.border = Border(top=thin, bottom=thin, left=thin, right=thin)
                cell.alignment = Alignment(vertical='center', wrap_text=j in (3, 6, 10))
                if row == '비고':
                    cell.fill = GREY
            w2.cell(rr, 8).number_format = '#,##0.#'
            if memo and any(k in memo for k in ('확인', '잘림')):
                w2.cell(rr, 10).font = Font(name='Malgun Gothic', size=10, color='FFC00000')
            if rn.startswith('갱신형'):
                for j in (8, 11):
                    w2.cell(rr, j).fill = GREEN
                w2.cell(rr, 11).font = Font(name='Malgun Gothic', size=10, bold=True, color=GTXT)
    for j, wd in enumerate([5, 13, 34, 20, 6, 50, 24, 10, 22, 44, 22], 1):
        w2.column_dimensions[L(j)].width = wd
    w2.freeze_panes = 'A3'
    w2.sheet_properties.pageSetUpPr.fitToPage = True
    w2.page_setup.orientation = 'landscape'; w2.page_setup.fitToWidth, w2.page_setup.fitToHeight = 1, 0
    w2.auto_filter.ref = f'A2:{L(len(head))}{w2.max_row}'

    # 시트3 갱신 판정표
    w3 = wb.create_sheet('갱신 판정표')
    w3.append(['계약별 갱신 판정 (v3.6 3-1장) – ① 갱신 표시 ② 실손 ③ 종신·연금 주계약 ④ 같은 계약 내 일부만 갱신 표시 ⑤ 단기납 ⑥ 근거 없음'])
    w3.append(['No', '보험사', '상품', '판정', '갱신형 담보', '확인 필요 담보', '보장 만기(나이)', '비고'])
    rows3 = RENEW_TABLE
    for r in rows3:
        w3.append(list(r))
        rr = w3.max_row
        if r[3].startswith(('갱신형', '혼합')):
            w3.cell(rr, 4).fill = GREEN; w3.cell(rr, 4).font = Font(name='Malgun Gothic', size=10, bold=True, color=GTXT)
    for row in w3.iter_rows():
        for cell in row:
            if cell.font.color is None or cell.font.color.rgb != GTXT:
                cell.font = Font(name='Malgun Gothic', size=10, bold=cell.row in (1, 2))
            cell.alignment = Alignment(vertical='center', wrap_text=True)
    for j, wd in enumerate([5, 10, 26, 22, 50, 36, 18, 34], 1):
        w3.column_dimensions[L(j)].width = wd
    wb.save(out)


if __name__ == '__main__':
    build(sys.argv[1], sys.argv[3])
    print(sys.argv[3])
__EOF_sj_bojang_excel__
cp "$1" tpl.xlsx
cat > run.sh <<'__EOF_run__'
#!/bin/bash
# 사용: bash run.sh 신정원.pdf  (sj_tools.zip 푼 폴더에서)
set -e; H=$(cd "$(dirname "$0")" && pwd); P="$1"
NM=$(pdftotext -layout "$P" - | grep -m1 -oP '^\s*\K\S+(?=\(\d+세)'); D=$(date +%Y%m%d); O="/home/claude/out"; mkdir -p "$O"
python3 "$H/sj_parse.py" "$P" "$O/data.py" > "$O/parse.log"; head -1 "$O/parse.log"
python3 "$H/sj_brief.py" "$O/data.py"
python3 "$H/sj_bojang_excel.py" "$H/tpl.xlsx" "$O/data.py" "$O/raw.xlsx" >/dev/null
cp "$O/raw.xlsx" "$O/${NM}님_보장분석표_${D}.xlsx"
soffice --headless --calc --convert-to xlsx --outdir "$O/done" "$O/${NM}님_보장분석표_${D}.xlsx" >/dev/null 2>&1
echo "EXCEL=$O/done/${NM}님_보장분석표_${D}.xlsx"
__EOF_run__
echo 20261127e > VERSION
bash run.sh "$2"
