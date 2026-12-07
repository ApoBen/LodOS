#!/usr/bin/env python3
"""PC host-side sibling-proot server for the LodOS DroidDeck bwrap shim."""
import array
import base64
import json
import os
import signal
import socket
import struct
import subprocess
import sys


def exact(sock, n):
    data = bytearray()
    while len(data) < n:
        part = sock.recv(n - len(data))
        if not part:
            raise EOFError("short request")
        data.extend(part)
    return bytes(data)


def guest_path(rootfs, path):
    """Resolve a guest absolute path without allowing it to escape ROOTFS."""
    if not isinstance(path, str) or not path.startswith("/"):
        raise ValueError("invalid guest path")
    target = os.path.abspath(os.path.join(rootfs, path.lstrip("/")))
    if os.path.commonpath((rootfs, target)) != rootfs:
        raise ValueError("guest path escapes rootfs")
    return target


def prepare_op(rootfs, op):
    """Materialize bwrap operations that proot cannot express as bind flags."""
    typ, dest = op.get("t"), op.get("dest")
    if typ == "bind":
        return
    target = guest_path(rootfs, dest)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    if typ == "dir":
        os.makedirs(target, exist_ok=True)
        os.chmod(target, int(op.get("perms", 0o755)))
    elif typ == "symlink":
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if os.path.lexists(target):
            if os.path.isdir(target) and not os.path.islink(target):
                raise ValueError("symlink destination is a directory: " + dest)
            os.unlink(target)
        os.symlink(op["target"], target)
    elif typ == "file":
        with open(target, "wb") as stream:
            stream.write(base64.b64decode(op["data"]))
        os.chmod(target, int(op.get("perms", 0o600)))
    else:
        raise ValueError("unsupported operation: " + str(typ))


def recv_stdio(sock):
    data, anc, _, _ = sock.recvmsg(16, socket.CMSG_SPACE(3 * array.array("i").itemsize))
    fds = []
    for level, typ, payload in anc:
        if level == socket.SOL_SOCKET and typ == socket.SCM_RIGHTS:
            values = array.array("i")
            values.frombytes(payload[:len(payload) - len(payload) % values.itemsize])
            fds.extend(values)
    if len(fds) != 3:
        for fd in fds:
            os.close(fd)
        raise ValueError("expected stdin/stdout/stderr descriptors")
    return fds


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: lodos-bwrap-spawner.py SOCKET ROOTFS PROOT")
    path, rootfs, proot = map(os.path.abspath, sys.argv[1:])
    if not os.path.isdir(rootfs) or not os.access(proot, os.X_OK):
        raise SystemExit("rootfs or executable PC proot is missing")
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    listener.bind(path)
    os.chmod(path, 0o600)
    listener.listen(8)

    def cleanup(*_):
        listener.close()
        try:
            os.unlink(path)
        except FileNotFoundError:
            pass
        raise SystemExit(0)
    signal.signal(signal.SIGTERM, cleanup)
    signal.signal(signal.SIGINT, cleanup)

    while True:
        conn, _ = listener.accept()
        with conn:
            fds = []
            try:
                size = struct.unpack(">I", exact(conn, 4))[0]
                if size > 4 * 1024 * 1024:
                    raise ValueError("request too large")
                req = json.loads(exact(conn, size))
                fds = recv_stdio(conn)
                argv = req["argv"]
                if not isinstance(argv, list) or not argv or not all(isinstance(x, str) for x in argv):
                    raise ValueError("invalid argv")
                cmd = [proot, "-0", "-r", rootfs, "--link2symlink", "--sysvipc", "--kill-on-exit",
                       "-b", "/dev", "-b", "/sys"]
                for op in req.get("ops", []):
                    if op.get("t") == "bind":
                        src, dest = op["src"], op["dest"]
                        if src == "/" and dest == "/":
                            continue
                        # Absolute paths in a Flatpak request name guest paths. Resolve
                        # them against the shared rootfs for the sibling proot.
                        source = os.path.join(rootfs, src.lstrip("/")) if src.startswith("/") else src
                        if os.path.realpath(source) == os.path.realpath(os.path.join(rootfs, dest.lstrip("/"))):
                            continue
                        if not os.path.exists(source) and op.get("try"):
                            continue
                        dest_path = guest_path(rootfs, dest)
                        if not os.path.lexists(dest_path):
                            os.makedirs(os.path.dirname(dest_path), exist_ok=True)
                            if os.path.isdir(source):
                                os.makedirs(dest_path, exist_ok=True)
                            else:
                                open(dest_path, "ab").close()
                        cmd += ["-b", source + ":" + dest]
                    elif op.get("t") in ("dev", "proc"):
                        # The sibling guest's own /dev and /proc are sufficient for this PoC.
                        continue
                    else:
                        prepare_op(rootfs, op)
                cwd = req.get("cwd", "/")
                if not isinstance(cwd, str) or not cwd.startswith("/"):
                    raise ValueError("invalid cwd")
                cmd += ["-w", cwd, "/usr/bin/env", "-i"]
                env = req.get("env", {})
                if not isinstance(env, dict):
                    raise ValueError("invalid environment")
                for k, v in env.items():
                    if isinstance(k, str) and isinstance(v, str) and "=" not in k:
                        cmd.append(k + "=" + v)
                cmd += argv
                proc = subprocess.Popen(cmd, cwd="/", env={"PATH": "/usr/bin:/bin", "PROOT_TMP_DIR": os.path.join(rootfs, "tmp")},
                                        stdin=fds[0], stdout=fds[1], stderr=fds[2], close_fds=True)
                rc = proc.wait()
                conn.sendall(struct.pack(">i", rc if rc >= 0 else 128 - rc))
            except Exception as e:
                try:
                    conn.sendall(struct.pack(">i", 1))
                except OSError:
                    pass
                print("spawner request failed: " + str(e), file=sys.stderr)
            finally:
                for fd in fds:
                    try:
                        os.close(fd)
                    except OSError:
                        pass


if __name__ == "__main__":
    main()
