#!/usr/bin/env python3
"""User idle >= 20 min -> LodOS jobs get full speed; any keyboard/mouse input -> back to light limits.
Reads only the TIME of input events from /dev/input (user is in group 'input'); event contents are never stored.
No MemoryMax is ever set (user rule: no OOM kills); only MemoryHigh (throttle) / CPU weight / quota."""
import glob, os, select, subprocess, time

IDLE_S = int(os.environ.get("IDLE_S", 1200))
LOG = "/mnt/SSD/LodOS/orch/logs/runner.log"
PROFILES = {  # unit -> properties
    "busy": {"llama-qwen4": ["MemoryHigh=14G", "CPUQuota=600%"],
             "lodos-emulator": ["CPUWeight=20", "IOWeight=20", "CPUQuota=300%", "MemoryHigh=3G"],
             "lodos": ["CPUWeight=30", "IOWeight=30"]},
    "idle": {"llama-qwen4": ["MemoryHigh=23G", "CPUQuota="],
             "lodos-emulator": ["CPUWeight=100", "IOWeight=100", "CPUQuota=", "MemoryHigh=infinity"],
             "lodos": ["CPUWeight=100", "IOWeight=100"]},
}

def apply(name):
    for unit, props in PROFILES[name].items():
        subprocess.run(["systemctl", "--user", "set-property", "--runtime", unit, *props],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    with open(LOG, "a") as f:
        f.write(time.strftime("%Y-%m-%d %H:%M:%S") + f" IDLE-TUNE {name}\n")

def open_inputs():
    fds = []
    for p in glob.glob("/dev/input/event*"):
        try: fds.append(os.open(p, os.O_RDONLY | os.O_NONBLOCK))
        except OSError: pass
    return fds

def main():
    fds, last, state = open_inputs(), time.monotonic(), None
    apply("busy"); state = "busy"
    while True:
        r, _, _ = select.select(fds, [], [], 30)
        for fd in r:
            try:
                while os.read(fd, 4096): pass   # drain; content ignored
            except BlockingIOError: pass
            except OSError: fds.remove(fd); os.close(fd)
        if r:
            last = time.monotonic()
            if state != "busy": apply("busy"); state = "busy"
        elif time.monotonic() - last >= IDLE_S and state != "idle":
            apply("idle"); state = "idle"
        if not r and len(fds) == 0: fds = open_inputs()   # devices replugged

if __name__ == "__main__":
    assert set(PROFILES["busy"]) == set(PROFILES["idle"])
    main()
