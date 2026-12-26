#!/usr/bin/env bash
# L3 Linux verification: build BPF/Go, start collector, run integration tests,
# and save evidence. Run from anywhere:
#   bash scripts/verify_linux.sh
# Requires Ubuntu 22.04/24.04 with clang, libbpf-dev, bpftool, Go 1.22+.
set -euo pipefail

SOFT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOFT"

STAMP="$(date +%Y%m%d_%H%M%S)"
LOG="$SOFT/artifacts/linux_verify_${STAMP}.log"
mkdir -p "$SOFT/artifacts"
exec > >(tee "$LOG") 2>&1

echo "============================================================"
echo "L3 Linux verification"
echo "time: $(date -Is)"
echo "kernel: $(uname -a)"
echo "os: $(grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release 2>/dev/null | tr '\n' ' ' || true)"
echo "soft: $SOFT"
echo "log: $LOG"
echo "============================================================"

echo
echo "== 1. Toolchain check =="
missing=0
for tool in clang bpftool go make python3 curl; do
    if command -v "$tool" >/dev/null 2>&1; then
        echo "[OK] $tool: $(command -v "$tool")"
    else
        echo "[MISSING] $tool"
        missing=1
    fi
done
if [ "$missing" -ne 0 ]; then
    echo "Install missing packages first (see README / L3 setup notes)."
    exit 1
fi

if [ -r /sys/kernel/btf/vmlinux ]; then
    echo "[OK] /sys/kernel/btf/vmlinux exists"
else
    echo "[WARN] /sys/kernel/btf/vmlinux missing; CO-RE support may be limited"
fi

echo
echo "== 2. Build =="
make build-bpf
make build-go
ls -l "$SOFT/bin/collector" "$SOFT"/bpf/*.bpf.o

echo
echo "== 3. Cache sudo and start collector =="
sudo -v
sudo -n pkill -x collector 2>/dev/null || true
sleep 1
sudo -n env BPF_DIR="$SOFT/bpf" "$SOFT/bin/collector" >/tmp/l3_collector.log 2>&1 &
COLLECTOR_PID=$!
echo "collector pid wrapper: $COLLECTOR_PID"

api_up=0
for _ in $(seq 1 20); do
    if curl -fsS http://localhost:8090/api/summary >/dev/null 2>&1; then
        api_up=1
        break
    fi
    sleep 1
done
if [ "$api_up" -ne 1 ]; then
    echo "Collector API did not come up."
    echo "---- collector log ----"
    tail -100 /tmp/l3_collector.log || true
    exit 1
fi
echo "[OK] API is up"

echo
echo "== 4. Attached programs / maps =="
sudo -n bpftool prog list || true
echo
sudo -n bpftool map list || true

echo
echo "== 5. Integration tests =="
python3 tests/test_integration.py

echo
echo "== 6. Collector log tail =="
tail -80 /tmp/l3_collector.log || true

sudo -n pkill -x collector 2>/dev/null || true
echo
echo "============================================================"
echo "Verification complete. Evidence: $LOG"
echo "============================================================"
