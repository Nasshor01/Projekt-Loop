#!/usr/bin/env python3
"""Summarise combat_sim output.  usage: report.py artifacts.jsonl [artifacts.log] [--md out.md]"""
import json, sys, re, collections

def load(p):
    return [json.loads(l) for l in open(p, encoding='utf-8') if l.strip()]

def errors_by_battle(log_path):
    errs = collections.defaultdict(list); cur = None
    for l in open(log_path, encoding='utf-8', errors='ignore'):
        m = re.match(r'SIM_BATTLE_BEGIN (\d+)', l)
        if m: cur = int(m.group(1)); continue
        if 'SCRIPT ERROR' in l or (l.startswith('ERROR:') and 'leaked' not in l and 'still in use' not in l):
            errs[cur].append(l.strip()[:220])
    return errs

def main():
    recs = load(sys.argv[1])
    errs = errors_by_battle(sys.argv[2]) if len(sys.argv) > 2 and not sys.argv[2].startswith('--') else {}
    base = {r['encounter'] + '|' + str(r['i'] % 1000): r for r in recs if not r['artifacts']}
    base_list = [r for r in recs if not r['artifacts']]
    nb = len(base_list)
    # fights are paired in order: baseline k ↔ artifact fight k (k = index within artifact block)
    rows = []
    groups = collections.OrderedDict()
    for r in recs[nb:]:
        groups.setdefault(r['artifacts'][0] if r['artifacts'] else '-', []).append(r)
    for name, rs in groups.items():
        dwin, dhp, dturn, anomalies, errcount = 0, 0, 0, collections.Counter(), 0
        for k, r in enumerate(rs):
            b = base_list[k % nb]
            dwin += int(r['won']) - int(b['won'])
            dhp += (r['hp_end'] if r['won'] else 0) - (b['hp_end'] if b['won'] else 0)
            dturn += r['turns'] - b['turns']
            anomalies.update(r['anomalies'])
            errcount += len(errs.get(r['i'], []))
        n = len(rs)
        rows.append((name, n, sum(x['won'] for x in rs), dwin, dhp / n, dturn / n, dict(anomalies), errcount))
    rows.sort(key=lambda x: (x[3], x[4]), reverse=True)
    bw = sum(x['won'] for x in base_list)
    print(f"baseline: {bw}/{nb} wins, avg hp left {sum(x['hp_end'] for x in base_list if x['won'])/max(1,bw):.1f}")
    print(f"{'artifact':32} {'n':>3} {'win':>4} {'Δwin':>5} {'ΔHP':>7} {'Δturns':>7}  anomalies / errors")
    for name, n, w, dw, dh, dt, an, ec in rows:
        print(f"{name:32} {n:>3} {w:>4} {dw:>+5} {dh:>+7.1f} {dt:>+7.1f}  {an if an else ''} {('ERR x%d' % ec) if ec else ''}")

if __name__ == '__main__':
    main()
