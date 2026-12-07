#!/bin/bash
set -e; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)"
F=native/lodos-wl/src/lib.rs
grep -q 'c2d_avg_us' native/lodos-wl/src/*.rs || { echo "no c2d stat"; exit 1; }
grep -q 'simulated_frame_done' $F && { echo "remove simulated_frame_done (hollow test)"; exit 1; }
grep -q 'struct ShmCopyWorker' $F || { echo "no ShmCopyWorker"; exit 1; }
grep -q 'fn run_shm_copy_job' $F || { echo "no run_shm_copy_job"; exit 1; }
# non-test callers of copy_shm_buffer must be exactly 1, inside run_shm_copy_job
python3 - "$F" <<'PY' || { echo "copy_shm_buffer must only be called from run_shm_copy_job"; exit 1; }
import re,sys
src=open(sys.argv[1]).read()
lines=src.split('\n'); fn=None; depth=0; intest=False; tdepth=0; calls=[]
for l in lines:
    if re.match(r'\s*#\[cfg\(test\)\]',l): intest=True; tdepth=None; continue
    m=re.match(r'\s*(pub(\(crate\))?\s+)?fn\s+(\w+)',l)
    if m: fn=m.group(3)
    if intest and tdepth is None and ('{' in l): tdepth=depth
    if 'copy_shm_buffer(' in l and not re.match(r'\s*(pub\s+)?fn\s+copy_shm_buffer',l) and not intest: calls.append(fn)
    depth+=l.count('{')-l.count('}')
    if intest and tdepth is not None and depth<=tdepth: intest=False
print("non-test copy_shm_buffer callers:",calls)
sys.exit(0 if calls==['run_shm_copy_job'] else 1)
PY
for t in $(grep -oE 'fn t401_\w+' $F | awk '{print $2}'); do
  awk -v t="$t" '$0~"fn "t"\\("{f=1} f{print} f&&/^    }$/{exit}' $F | grep -qE 'ShmCopyWorker|run_shm_copy_job' || { echo "$t does not exercise ShmCopyWorker"; exit 1; }
done
# review 12-03 b: worker must be the real one (no test-local copy) and commit handler must submit to it
[ "$(grep -c 'struct ShmCopyWorker' $F)" = 1 ] || { echo "exactly one struct ShmCopyWorker (no test-local redefinition)"; exit 1; }
python3 - "$F" <<'PY2' || exit 1
import re,sys
src=open(sys.argv[1]).read()
i=src.find('BufferAssignment::NewBuffer(buffer)')
if i<0: print("no NewBuffer arm"); sys.exit(1)
arm=src[i:i+6000]
if '.submit(' not in arm: print("commit NewBuffer arm must call worker .submit("); sys.exit(1)
# run_shm_copy_job callers outside tests: only worker job fn or headless sync helper
body=src.split('#[cfg(test)]')[0] if False else src
calls=[]; fn=None; intest=False; depth=0; tdepth=None
for l in src.split('\n'):
    if re.match(r'\s*#\[cfg\(test\)\]',l): intest=True; tdepth=None; continue
    m=re.match(r'\s*(pub(\(crate\))?\s+)?fn\s+(\w+)',l)
    if m: fn=m.group(3)
    if intest and tdepth is None and '{' in l: tdepth=depth
    if 'run_shm_copy_job(' in l and not re.match(r'\s*(pub\s+)?fn\s+run_shm_copy_job',l) and not intest: calls.append(fn)
    depth+=l.count('{')-l.count('}')
    if intest and tdepth is not None and depth<=tdepth: intest=False
bad=[c for c in calls if c not in ('run_shm_copy_worker_job','headless_copy_sync')]
print("run_shm_copy_job callers:",calls)
sys.exit(1 if bad else 0)
PY2
for t in $(grep -oE 'fn t401_\w+' $F | awk '{print $2}'); do
  awk -v t="$t" '$0~"fn "t"\\("{f=1} f{print} f&&/^    }$/{exit}' $F | grep -q 'ShmCopyWorker::new' || { echo "$t must construct the real ShmCopyWorker::new"; exit 1; }
done
n=$(grep -c 'fn t401_' $F); [ "$n" -ge 3 ] || { echo "need 3 t401 tests ($n)"; exit 1; }
(cd native/lodos-wl && cargo test t401_ 2>&1 | tail -5) | tee /dev/stderr | grep -qE 'test result: ok\. [3-9][0-9]* passed' || { echo "t401 tests fail"; exit 1; }
scripts/build-rs.sh native/lodos-wl >/dev/null 2>&1 || { echo "android build fail"; exit 1; }
grep -q '^## T401 async SHM copy' docs/research/phone-zero-copy.md || { echo "no doc"; exit 1; }
grep -qE '^EXPECTED_CLIENT_MS=[0-9]+' docs/research/phone-zero-copy.md || { echo "no EXPECTED_CLIENT_MS"; exit 1; }
echo PASS
