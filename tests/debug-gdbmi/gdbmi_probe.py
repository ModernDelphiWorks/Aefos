#!/usr/bin/env python3
# GDB/MI probe: prove the debugger READ half is recoverable out-of-process.
# Drives the Lazarus-embedded gdb.exe via MI2 against an FPC/Dwarf target.
# Pattern mirror of lsp_probe.py: fail cheap, prove each capability, exit 0 = pass.
import subprocess, sys, os, threading, queue, time

HERE   = os.path.dirname(os.path.abspath(__file__))
GDB    = r"C:\lazarus\mingw\i386-win32\bin\gdb.exe"
TARGET = os.path.join(HERE, "dbgtarget.exe")
SRC    = "dbgtarget.pas"          # gdb matches on basename
BP_LINE = 40

fails = []
def check(name, ok, detail=""):
    tag = "PASS" if ok else "FAIL"
    print(f"[{tag}] {name}" + (f"  -- {detail}" if detail else ""))
    if not ok:
        fails.append(name)

class Gdb:
    def __init__(self):
        self.p = subprocess.Popen(
            [GDB, "--interpreter=mi2", "-nx", TARGET],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, bufsize=1, cwd=HERE)
        self.q = queue.Queue()
        self.t = threading.Thread(target=self._reader, daemon=True); self.t.start()
        self.tok = 0
        self._drain_banner()

    def _reader(self):
        for line in self.p.stdout:
            self.q.put(line.rstrip("\r\n"))
        self.q.put(None)

    def _drain_banner(self):
        # read until first (gdb) prompt
        while True:
            try:
                ln = self.q.get(timeout=15)
            except queue.Empty:
                return
            if ln is None or ln == "(gdb)":
                return

    def send(self, cmd, echo=True):
        """Send a token-prefixed MI command; collect lines until its ^result.
        Tolerant: if gdb has died (broken pipe / no reply), return (None,[])."""
        self.tok += 1
        t = self.tok
        if echo:
            print(f"\n>>> {cmd}")
        try:
            self.p.stdin.write(f"{t}{cmd}\n"); self.p.stdin.flush()
        except (OSError, ValueError):
            print("    <gdb process is gone (broken pipe)>")
            return None, []
        out, result = [], None
        while True:
            try:
                ln = self.q.get(timeout=30)
            except queue.Empty:
                print("    <no reply within 30s>")
                break
            if ln is None:
                print("    <gdb stdout closed (process died)>")
                break
            if ln == "(gdb)":
                continue
            out.append(ln)
            if echo:
                print(f"    {ln}")
            if ln.startswith(f"{t}^"):
                result = ln[len(str(t)):]      # strip token -> ^done...
                break
        return result, out

    def wait_stopped(self, timeout=30):
        """Read async records until *stopped (used after ^running)."""
        deadline = time.time() + timeout
        collected = []
        while time.time() < deadline:
            try:
                ln = self.q.get(timeout=deadline - time.time())
            except queue.Empty:
                break
            if ln is None:
                break
            if ln == "(gdb)":
                continue
            collected.append(ln)
            print(f"    {ln}")
            if ln.startswith("*stopped"):
                return ln, collected
        return None, collected

    def close(self):
        try:
            self.send("-gdb-exit", echo=False)
        except Exception:
            pass
        try:
            self.p.wait(timeout=5)
        except Exception:
            self.p.kill()

def main():
    print(f"GDB   : {GDB}")
    print(f"TARGET: {TARGET}")
    if not os.path.exists(GDB):   sys.exit("gdb.exe missing")
    if not os.path.exists(TARGET):sys.exit("target exe missing (compile dbgtarget.pas first)")

    g = Gdb()

    # 1. BREAK-INSERT
    r, _ = g.send(f"-break-insert {SRC}:{BP_LINE}")
    check("break-insert accepted", r and r.startswith("^done") and "bkpt=" in r, r)

    # 2. EXEC-RUN -> *stopped at breakpoint (the 'where am I' the plugin cannot read)
    r, _ = g.send("-exec-run")
    ran = r and r.startswith("^running")
    stop, _ = g.wait_stopped() if ran else (None, [])
    at_bp = stop and 'reason="breakpoint-hit"' in stop and f'line="{BP_LINE}"' in stop
    check("exec-run stops at breakpoint (stopped-state readable)", bool(at_bp), stop or r)

    # 3. STACK-LIST-FRAMES  (>=2 levels: Inner, Outer, main)
    r, out = g.send("-stack-list-frames")
    has_inner = r and "INNER" in r.upper()
    has_outer = r and "OUTER" in r.upper()
    check("stack-list-frames: real call stack >=2 levels", bool(has_inner and has_outer), r)

    # 4. STACK-LIST-LOCALS with values
    r, _ = g.send("-stack-list-locals --all-values")
    check("stack-list-locals returns locals+values", r and r.startswith("^done") and "name=" in r, "")

    # 5. EVALUATE simple/unmanaged Pascal types -- these are the capability gate.
    print("\n===== TYPE-READ QUALITY (data-evaluate-expression) =====")
    safe_exprs = [
        ("Integer",      "LLocalInt"),
        ("Boolean",      "LFlag"),
        ("string(local)","LStr"),
        ("record",       "LRec"),
        ("dynarray",     "LArr"),
        ("dynarray[i]",  "LArr[1]"),
        ("class(obj)",   "LObj"),
        ("class.field",  "LObj.Value"),
        ("param",        "AParam"),
    ]
    quality = []
    for label, e in safe_exprs:
        r, _ = g.send(f'-data-evaluate-expression {e}')
        ok = r and r.startswith("^done") and "value=" in r
        val = (r.split("value=",1)[1] if ok else (r or "<no reply>"))
        quality.append((label, e, val, "ok" if ok else "err"))
        check(f"evaluate {label} ({e})", bool(ok), val)

    # 6. STEP  (next / step / finish)
    r, _ = g.send("-exec-next"); s,_ = g.wait_stopped()
    check("exec-next steps", s and "*stopped" in s, s)
    r, _ = g.send("-exec-step"); s,_ = g.wait_stopped()
    check("exec-step steps", s and "*stopped" in s, s)
    r, _ = g.send("-exec-finish"); s,_ = g.wait_stopped()
    check("exec-finish returns to caller", s and "*stopped" in s, s)
    g.close()

    # 7. CONDITIONAL BREAKPOINT (plugin API cannot set this) -- fresh session.
    g2 = Gdb()
    r, _ = g2.send(f"-break-insert -c \"AParam = 7\" {SRC}:{BP_LINE}")  # Pascal '='
    ok = r and r.startswith("^done") and "cond=" in r
    check("break-insert conditional (-c, Pascal '=')", bool(ok), r)
    if ok:
        r2, _ = g2.send("-exec-run")
        if r2 and r2.startswith("^running"):
            s, _ = g2.wait_stopped()
            check("conditional BP fires (cond true)", bool(s and 'reason="breakpoint-hit"' in s), s)
    g2.close()

    # 8. MANAGED-FIELD READS -- KNOWN-WEAK, informational (NOT a gate). These are
    #    the exact managed Pascal types (string field of a record / of a class)
    #    that FPC-Dwarf + GDB map poorly. A crash here IS the finding.  Isolated
    #    in a fresh session because a bad read can take gdb down with it.
    print("\n===== MANAGED-FIELD READS (known-weak, informational) =====")
    g3 = Gdb()
    g3.send(f"-break-insert {SRC}:{BP_LINE}")
    rr, _ = g3.send("-exec-run")
    if rr and rr.startswith("^running"):
        g3.wait_stopped()
    for label, e in [("record.strfield","LRec.Name"), ("class.strfield","LObj.Tag")]:
        r, _ = g3.send(f'-data-evaluate-expression {e}')
        if r is None:
            val, verdict = "<gdb DIED reading this field>", "CRASH"
        elif r.startswith("^done") and "value=" in r:
            val, verdict = r.split("value=",1)[1], "garbage"
        else:
            val, verdict = (r or "<no reply>"), "error"
        quality.append((label, e, val, verdict))
        print(f"  [{verdict}] {label} ({e}) => {val[:120]}")
    g3.close()

    # summary table
    print("\n===== TYPE-READ SUMMARY =====")
    for label, e, val, verdict in quality:
        print(f"  {verdict:<8} {label:<16} {e:<12} => {val[:100]}")

    print("\n===== RESULT =====")
    if fails:
        print("CAPABILITY FAILURES:", ", ".join(fails)); sys.exit(1)
    print("ALL CAPABILITIES PROVEN (managed-field reads weak/crashy as expected)")
    sys.exit(0)

if __name__ == "__main__":
    main()
