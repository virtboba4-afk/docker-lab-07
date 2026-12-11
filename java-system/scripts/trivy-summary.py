"""Сводка отчёта Trivy (JSON из stdin): число уязвимостей по уровням отдельно для OS-пакетов и jar."""
import collections, json, sys
img = sys.argv[1]
data = json.load(sys.stdin)
for r in data.get("Results", []):
    c = collections.Counter(v["Severity"] for v in r.get("Vulnerabilities") or [])
    kind = "OS" if r.get("Class") == "os-pkgs" else "jar"
    print(f"{img:34} {kind:4} total={sum(c.values()):3}  CRITICAL={c['CRITICAL']:2} HIGH={c['HIGH']:3} "
          f"MEDIUM={c['MEDIUM']:3} LOW={c['LOW']:3}  ({r['Target'][:45]})")
