"""Разбор вывода `docker build --progress=plain`: какие шаги CACHED, какие выполнены заново."""
import re, sys
names, status = {}, {}
for line in open(sys.argv[1], encoding='utf-8', errors='replace'):
    line = line.rstrip('\n')
    m = re.match(r'#(\d+) (\[[^\]]*?\d+/\d+\] (.+))$', line)
    if m and m.group(1) not in names:
        names[m.group(1)] = (m.group(2), m.group(3))
    m = re.match(r'#(\d+) (CACHED|DONE [\d.]+s)', line)
    if m:
        status[m.group(1)] = m.group(2)
for i, (n, instr) in sorted(names.items(), key=lambda kv: int(kv[0])):
    if instr.startswith('FROM'):
        continue
    st = status.get(i, '?')
    print(f"{'CACHED ' if st == 'CACHED' else 'REBUILT'} {st:>12}  {n[:120]}")
