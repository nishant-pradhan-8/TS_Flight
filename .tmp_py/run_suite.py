#!/usr/bin/env python3
"""Run A/B/C SQL tests + 08_verification via TDS (pymssql), draining all result sets."""
from __future__ import annotations

import re
import sys
import time
from pathlib import Path

from pymssql import _mssql

ROOT = Path("/Users/nishantpradhan/Documents/TSI_FlightReservation")
OUT = ROOT / "sql" / "evidence" / "combined_rerun"
OUT.mkdir(parents=True, exist_ok=True)

SCRIPTS = [
    ("A_constraint", ROOT / "sql/tests/A_constraint.sql"),
    ("A_procedure", ROOT / "sql/tests/A_procedure.sql"),
    ("A_trigger", ROOT / "sql/tests/A_trigger.sql"),
    ("B_constraint", ROOT / "sql/tests/B_constraint.sql"),
    ("B_procedure", ROOT / "sql/tests/B_procedure.sql"),
    ("B_trigger", ROOT / "sql/tests/B_trigger.sql"),
    ("C_constraint", ROOT / "sql/tests/C_constraint.sql"),
    ("C_procedure", ROOT / "sql/tests/C_procedure.sql"),
    ("C_trigger", ROOT / "sql/tests/C_trigger.sql"),
    ("verification", ROOT / "sql/08_verification.sql"),
]

GO_RE = re.compile(r"(?im)^\s*GO\s*(?:--.*)?$")


def split_batches(sql: str) -> list[str]:
    return [p.strip() for p in GO_RE.split(sql) if p.strip()]


def drain_results(conn: _mssql.MSSQLConnection) -> list[list]:
    """Consume every result set so subsequent statements in the batch execute."""
    all_rows: list[list] = []
    while True:
        rows: list = []
        try:
            for row in conn:
                rows.append(row)
        except Exception:
            pass
        all_rows.append(rows)
        if not conn.nextresult():
            break
    return all_rows


def run_batch(conn: _mssql.MSSQLConnection, batch: str) -> list[list]:
    conn.execute_query(batch)
    return drain_results(conn)


def main() -> int:
    summary_lines: list[str] = []
    ver_fail_rows: list[str] = []
    ver_pass_cells = 0

    conn = _mssql.connect(
        server="localhost",
        port=14333,
        user="sa",
        password="Tsi_Passw0rd!",
        database="TSI_DB",
    )

    current_msgs: list[str] = []

    def handler(msgstate, severity, srvname, procname, line, msgtext):
        text = msgtext.decode("utf-8", errors="replace") if isinstance(msgtext, (bytes, bytearray)) else str(msgtext)
        text = text.rstrip("\r\n")
        if not text:
            return
        current_msgs.append(text)
        if (
            text.startswith(("PASS", "FAIL", "SKIP", "NOT EXECUTED", "---"))
            or text.startswith("===")
        ):
            print(text, flush=True)

    conn.set_msghandler(handler)

    for name, path in SCRIPTS:
        print(f"\n######## RUNNING {name}: {path.name} ########", flush=True)
        t0 = time.time()
        sql = path.read_text(encoding="utf-8")
        sql = re.sub(r"(?im)^\s*:r\b.*$", "", sql)
        batches = split_batches(sql)
        file_msgs: list[str] = []
        errors: list[str] = []
        file_fail_rows: list[str] = []
        file_pass_cells = 0

        for i, batch in enumerate(batches, 1):
            current_msgs = []
            try:
                result_sets = run_batch(conn, batch)
                for rows in result_sets:
                    for row in rows:
                        if isinstance(row, dict):
                            vals = list(row.values())
                            # dict has both int and name keys — dedupe by taking name keys only
                            named = [row[k] for k in row.keys() if isinstance(k, str)]
                            s = " | ".join("" if c is None else str(c) for c in (named or vals[: len(vals) // 2]))
                        else:
                            s = " | ".join("" if c is None else str(c) for c in row)
                        if re.search(r"\bFAIL\b", s):
                            file_fail_rows.append(s)
                        if re.search(r"\bPASS\b", s):
                            file_pass_cells += 1
            except Exception as e:
                err = f"BATCH {i}/{len(batches)} ERROR: {e}"
                errors.append(err)
                print(err, flush=True)
                try:
                    run_batch(conn, "IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;")
                except Exception as rb_e:
                    print(f"ROLLBACK FAILED: {rb_e}", flush=True)
                    # reconnect
                    try:
                        conn.close()
                    except Exception:
                        pass
                    conn = _mssql.connect(
                        server="localhost",
                        port=14333,
                        user="sa",
                        password="Tsi_Passw0rd!",
                        database="TSI_DB",
                    )
                    conn.set_msghandler(handler)
            file_msgs.extend(current_msgs)

        elapsed = time.time() - t0
        passes = [m for m in file_msgs if m.startswith("PASS")]
        fails = [m for m in file_msgs if m.startswith("FAIL")]
        skips = [m for m in file_msgs if m.startswith("SKIP") or m.startswith("NOT EXECUTED")]

        if name == "verification":
            ver_fail_rows = file_fail_rows
            ver_pass_cells = file_pass_cells

        (OUT / f"{name}.txt").write_text(
            "\n".join(file_msgs + ([""] + errors if errors else []) + ([""] + [f"FAIL_ROW: {r}" for r in file_fail_rows] if file_fail_rows else []))
            + "\n",
            encoding="utf-8",
        )
        line = (
            f"{name}: PASS={len(passes)} FAIL={len(fails)} SKIP={len(skips)} "
            f"result_FAIL_rows={len(file_fail_rows)} result_PASS_cells={file_pass_cells} "
            f"batches={len(batches)} errors={len(errors)} elapsed_s={elapsed:.1f}"
        )
        summary_lines.append(line)
        print(line, flush=True)

    try:
        conn.close()
    except Exception:
        pass

    def file_counts(prefix: str) -> tuple[int, int]:
        p = f = 0
        for name, _ in SCRIPTS:
            if not name.startswith(prefix):
                continue
            text = (OUT / f"{name}.txt").read_text(encoding="utf-8")
            for ln in text.splitlines():
                if ln.startswith("PASS"):
                    p += 1
                elif ln.startswith("FAIL"):
                    f += 1
        return p, f

    a_pc, a_fc = file_counts("A_")
    b_pc, b_fc = file_counts("B_")
    c_pc, c_fc = file_counts("C_")
    good = (
        a_pc == 40
        and a_fc == 0
        and b_pc == 25
        and b_fc == 0
        and c_pc == 35
        and c_fc == 0
        and len(ver_fail_rows) == 0
    )

    final = [
        "",
        "======== COMBINED SUMMARY ========",
        *summary_lines,
        f"A tests: PASS={a_pc} FAIL={a_fc} (target 40)",
        f"B tests: PASS={b_pc} FAIL={b_fc} (target 25)",
        f"C tests: PASS={c_pc} FAIL={c_fc} (target 35)",
        f"verification result PASS cells≈{ver_pass_cells} FAIL rows={len(ver_fail_rows)}",
        f"GOOD_TO_GO: {good}",
    ]
    if ver_fail_rows:
        final.append("verification FAIL rows:")
        final.extend(f"  {r}" for r in ver_fail_rows[:40])
    final_text = "\n".join(final) + "\n"
    (OUT / "SUMMARY.txt").write_text(final_text, encoding="utf-8")
    print(final_text, flush=True)
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
