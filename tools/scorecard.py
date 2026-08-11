#!/usr/bin/env python3
"""
scorecard.py - grade a Meridian FS capstone submission out of 100.

Runs the checks described in rubric/SCORING.md and prints a markdown scorecard.
Driven by tools/self-check.sh (or tools/self-check.ps1 on Windows); it also
runs standalone.

Design rules:
  * Standard library only. No pip install required.
  * Never raise. A check that cannot run scores zero and says why.
  * Never fail the build. Exit code is always 0 unless --strict is passed.

Usage:
    python3 tools/scorecard.py                    # everything
    python3 tools/scorecard.py --challenge 3      # just challenge 3
    python3 tools/scorecard.py --json out.json    # also write JSON
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# The scorecard is full of emoji. When stdout is a pipe or a file, Python picks
# the locale encoding - cp1252 on a typical Windows box - and printing a single
# green circle raises UnicodeEncodeError, killing the run. Force UTF-8 and fall
# back to replacement characters rather than dying.
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

DB_NAME = "MeridianFS"
CONTAINER = "mfs-mssql"
USER_SCHEMAS = ("ref", "ops", "stock", "audit", "rpt", "sec", "core")

# Performance gate: logical reads for the single-work-order view query.
# Generous - one sensible covering index clears it comfortably.
PERF_MAX_LOGICAL_READS = 400

HONESTY_CAP = 40


# ---------------------------------------------------------------------------
# Result plumbing
# ---------------------------------------------------------------------------

@dataclass
class Check:
    label: str
    points: int
    earned: int = 0
    note: str = ""

    @property
    def ok(self) -> bool:
        return self.earned >= self.points


@dataclass
class Challenge:
    number: int
    title: str
    checks: list[Check] = field(default_factory=list)

    def add(self, label: str, points: int, earned: int, note: str = "") -> None:
        self.checks.append(Check(label, points, max(0, min(points, earned)), note))

    def passed(self, label: str, points: int, condition: bool, note: str = "") -> None:
        self.add(label, points, points if condition else 0, note)

    @property
    def earned(self) -> int:
        return sum(c.earned for c in self.checks)

    @property
    def possible(self) -> int:
        return sum(c.points for c in self.checks)


# ---------------------------------------------------------------------------
# SQL access
# ---------------------------------------------------------------------------

class Sql:
    """Thin sqlcmd wrapper. Prefers a local sqlcmd, falls back to docker exec."""

    def __init__(self) -> None:
        self.host = os.environ.get("MSSQL_HOST", "localhost")
        self.port = os.environ.get("MSSQL_PORT", "11433")
        self.user = os.environ.get("MSSQL_USER", "sa")
        self.password = os.environ.get("MSSQL_PASSWORD", "Capstone!Local1")
        self.mode = self._detect()
        self.error = "" if self.mode else "no SQL Server reachable (no sqlcmd, no container)"

    def _detect(self) -> str | None:
        if shutil.which("sqlcmd") and self._probe("local"):
            return "local"
        if shutil.which("docker") and self._probe("docker"):
            return "docker"
        return None

    def _probe(self, mode: str) -> bool:
        try:
            out = self._invoke(mode, "SELECT 1", db="master", timeout=25)
            return out is not None and "1" in out
        except Exception:
            return False

    def _invoke(self, mode: str, query: str, db: str | None = None,
                timeout: int = 180) -> str | None:
        db = db or DB_NAME
        args = ["-U", self.user, "-P", self.password, "-C", "-b", "-I",
                "-h", "-1", "-W", "-s", "|", "-d", db, "-Q", query]
        if mode == "local":
            cmd = ["sqlcmd", "-S", f"{self.host},{self.port}"] + args
        else:
            cmd = ["docker", "exec", "-i", CONTAINER,
                   "/opt/mssql-tools18/bin/sqlcmd", "-S", "localhost"] + args
        try:
            p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        except Exception:
            return None
        if p.returncode != 0:
            return None
        return p.stdout

    def rows(self, query: str, db: str | None = None) -> list[list[str]]:
        """Run a query, return rows as lists of trimmed strings. [] on any failure."""
        if not self.mode:
            return []
        out = self._invoke(self.mode, "SET NOCOUNT ON; " + query, db=db)
        if out is None:
            return []
        result: list[list[str]] = []
        for line in out.splitlines():
            line = line.strip()
            if not line:
                continue
            if line.startswith("Changed database context") or line.startswith("Changed language"):
                continue
            if re.match(r"^\(\d+ rows? affected\)$", line):
                continue
            result.append([c.strip() for c in line.split("|")])
        return result

    def scalar(self, query: str, db: str | None = None) -> str | None:
        r = self.rows(query, db=db)
        if not r or not r[0]:
            return None
        v = r[0][0]
        return None if v == "NULL" else v

    def scalar_int(self, query: str, db: str | None = None, default: int = -1) -> int:
        v = self.scalar(query, db=db)
        try:
            return int(float(v))  # tolerate '5' and '5.0'
        except (TypeError, ValueError):
            return default

    def raw(self, query: str, db: str | None = None) -> str:
        if not self.mode:
            return ""
        return self._invoke(self.mode, query, db=db) or ""

    @property
    def db_exists(self) -> bool:
        return self.scalar_int(
            f"SELECT CASE WHEN DB_ID('{DB_NAME}') IS NULL THEN 0 ELSE 1 END",
            db="master", default=0) == 1


# ---------------------------------------------------------------------------
# File helpers
# ---------------------------------------------------------------------------

def read(rel: str) -> str:
    p = REPO / rel
    try:
        return p.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def exists(rel: str) -> bool:
    return (REPO / rel).exists()


def headings(text: str) -> set[str]:
    return {m.group(1).strip().lower()
            for m in re.finditer(r"^#{1,6}\s+(.+?)\s*$", text, re.MULTILINE)}


def has_headings(text: str, required: list[str]) -> tuple[int, list[str]]:
    found = headings(text)
    missing = [h for h in required if h.lower() not in found]
    return len(required) - len(missing), missing


def table_rows(text: str, under: str | None = None) -> int:
    """Count markdown table body rows, optionally only under a given heading."""
    if under:
        m = re.search(r"^#{1,6}\s+" + re.escape(under) + r"\s*$", text,
                      re.MULTILINE | re.IGNORECASE)
        if not m:
            return 0
        nxt = re.search(r"^#{1,6}\s+", text[m.end():], re.MULTILINE)
        text = text[m.end(): m.end() + nxt.start()] if nxt else text[m.end():]
    count = 0
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("|") and s.endswith("|"):
            cells = [c.strip() for c in s.strip("|").split("|")]
            if all(re.fullmatch(r":?-{2,}:?", c) for c in cells if c):
                continue
            if any(cells):
                count += 1
    return max(0, count - 1)  # discount the header row


def bullets(text: str, under: str | None = None) -> int:
    if under:
        m = re.search(r"^#{1,6}\s+" + re.escape(under) + r"\s*$", text,
                      re.MULTILINE | re.IGNORECASE)
        if not m:
            return 0
        nxt = re.search(r"^#{1,6}\s+", text[m.end():], re.MULTILINE)
        text = text[m.end(): m.end() + nxt.start()] if nxt else text[m.end():]
    return len(re.findall(r"^\s*(?:[-*+]|\d+\.)\s+\S", text, re.MULTILINE))


def section_nonempty(text: str, heading: str) -> bool:
    """True when a section has real content.

    A section ends at the next heading of the SAME OR HIGHER level, not at the
    next heading of any level - otherwise a section whose first child is a
    sub-heading reads as empty.
    """
    m = re.search(r"^(#{1,6})\s+" + re.escape(heading) + r"\s*$", text,
                  re.MULTILINE | re.IGNORECASE)
    if not m:
        return False
    level = len(m.group(1))
    rest = text[m.end():]
    nxt = re.search(r"^#{1," + str(level) + r"}\s+\S", rest, re.MULTILINE)
    body = rest[: nxt.start()] if nxt else rest
    return len(body.strip()) > 20


def sql_files(*dirs: str) -> list[Path]:
    out: list[Path] = []
    for d in dirs:
        p = REPO / d
        if p.is_dir():
            out.extend(sorted(p.rglob("*.sql")))
    return out


def strip_sql_comments(sql: str) -> str:
    sql = re.sub(r"/\*.*?\*/", " ", sql, flags=re.DOTALL)
    sql = re.sub(r"--[^\n]*", " ", sql)
    return sql


def strip_sql_strings(sql: str) -> str:
    return re.sub(r"'(?:[^']|'')*'", "''", sql)


# ---------------------------------------------------------------------------
# Static scans
# ---------------------------------------------------------------------------

BANNED = {
    "select_star": (re.compile(r"\bSELECT\s+\*", re.IGNORECASE), "SELECT *"),
    "nolock": (re.compile(r"\bNOLOCK\b|READ\s+UNCOMMITTED", re.IGNORECASE), "NOLOCK"),
    "print": (re.compile(r"^\s*PRINT\b", re.IGNORECASE | re.MULTILINE), "PRINT"),
    "float": (re.compile(r"\b(FLOAT|REAL)\b(?!\s*\))", re.IGNORECASE), "FLOAT/REAL"),
    "cursor": (re.compile(r"\bDECLARE\s+\w+\s+CURSOR\b", re.IGNORECASE), "cursor"),
}

# EXEC( / EXECUTE( on anything other than a bare literal, or sp_executesql
# whose statement argument is built with +
DYNAMIC_EXEC = re.compile(r"\bEXEC(?:UTE)?\s*\(\s*@", re.IGNORECASE)
DYNAMIC_CONCAT = re.compile(
    r"\bsp_executesql\b[^;]{0,400}?\+|\bSET\s+@\w*(?:sql|stmt|query|cmd)\w*\s*=[^;]*?\+",
    re.IGNORECASE | re.DOTALL)


def scan(paths: list[Path], key: str) -> list[str]:
    pattern, _ = BANNED[key]
    hits = []
    for p in paths:
        body = strip_sql_strings(strip_sql_comments(p.read_text(
            encoding="utf-8", errors="replace")))
        if pattern.search(body):
            hits.append(str(p.relative_to(REPO)))
    return hits


def scan_dynamic_sql(paths: list[Path]) -> list[str]:
    hits = []
    for p in paths:
        raw = p.read_text(encoding="utf-8", errors="replace")
        body = strip_sql_comments(raw)
        if DYNAMIC_EXEC.search(body) or DYNAMIC_CONCAT.search(body):
            hits.append(str(p.relative_to(REPO)))
    return hits


# ---------------------------------------------------------------------------
# Challenges
# ---------------------------------------------------------------------------

def c01() -> Challenge:
    c = Challenge(1, "Requirement analysis")
    doc = read("docs/01-analysis.md")
    required = ["Entities", "Relationships", "Business Rules",
                "Conflicts and Contradictions", "Gaps and Unspecified Behaviour",
                "Assumptions", "Open Questions"]
    if not doc:
        for label, pts in [("File and headings", 1), ("Entities >= 8", 1),
                           ("Business rules >= 12", 1), ("Conflicts >= 5", 2),
                           ("Gaps >= 3", 1), ("Open questions >= 3", 1),
                           ("Assumptions state cost", 1)]:
            c.add(label, pts, 0, "docs/01-analysis.md not found")
        return c

    got, missing = has_headings(doc, required)
    c.passed("File and all 7 headings", 1, not missing,
             "missing: " + ", ".join(missing) if missing else "")

    ents = max(bullets(doc, "Entities"), table_rows(doc, "Entities"))
    c.passed("Entities >= 8", 1, ents >= 8, f"found {ents}")

    rules = max(bullets(doc, "Business Rules"), table_rows(doc, "Business Rules"))
    c.passed("Business rules >= 12", 1, rules >= 12, f"found {rules}")

    conf = max(table_rows(doc, "Conflicts and Contradictions"),
               bullets(doc, "Conflicts and Contradictions"))
    c.add("Conflicts >= 5, both sources cited", 2,
          2 if conf >= 5 else (1 if conf >= 3 else 0), f"found {conf}")

    gaps = max(bullets(doc, "Gaps and Unspecified Behaviour"),
               table_rows(doc, "Gaps and Unspecified Behaviour"))
    c.passed("Gaps >= 3", 1, gaps >= 3, f"found {gaps}")

    qs = len(re.findall(r"\?", _section(doc, "Open Questions")))
    c.passed("Open questions >= 3", 1, qs >= 3, f"found {qs}")

    assumptions = _section(doc, "Assumptions")
    cost_words = re.findall(r"cost|risk|if (?:this|it|that) is wrong|impact|consequence",
                            assumptions, re.IGNORECASE)
    c.passed("Assumptions state cost of being wrong", 1, len(cost_words) >= 3,
             f"{len(cost_words)} cost/risk statements")
    return c


def _section(text: str, heading: str) -> str:
    """Body of a section, ending at the next same-or-higher-level heading."""
    m = re.search(r"^(#{1,6})\s+" + re.escape(heading) + r"\s*$", text,
                  re.MULTILINE | re.IGNORECASE)
    if not m:
        return ""
    level = len(m.group(1))
    rest = text[m.end():]
    nxt = re.search(r"^#{1," + str(level) + r"}\s+\S", rest, re.MULTILINE)
    return rest[: nxt.start()] if nxt else rest


def c02(sql: Sql, deploy_ok: bool, redeploy_ok: bool) -> Challenge:
    c = Challenge(2, "Database design")
    schema_files = sql_files("db/schema")

    c.passed("db/schema deploys clean", 3, deploy_ok and bool(schema_files),
             "no scripts in db/schema" if not schema_files else "")
    c.passed("Second deploy also succeeds (idempotent)", 2,
             redeploy_ok and bool(schema_files),
             "no scripts in db/schema" if not schema_files else "")

    schemas = ", ".join(f"'{s}'" for s in USER_SCHEMAS)
    tables = sql.scalar_int(
        f"SELECT COUNT(*) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id "
        f"WHERE s.name IN ({schemas})", default=0)
    c.passed("At least 8 tables", 1, tables >= 8, f"found {tables}")

    unindexed = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.foreign_keys fk "
        "JOIN sys.foreign_key_columns fkc ON fkc.constraint_object_id = fk.object_id "
        "JOIN sys.schemas s ON s.schema_id = OBJECT_SCHEMA_NAME(fk.parent_object_id) "
        "   AND 1=0 "
        "WHERE 1=0", default=0)
    # simpler, schema-filtered version
    unindexed = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.foreign_keys fk "
        "JOIN sys.foreign_key_columns fkc ON fkc.constraint_object_id = fk.object_id "
        f"WHERE OBJECT_SCHEMA_NAME(fk.parent_object_id) IN ({schemas}) "
        "AND NOT EXISTS (SELECT 1 FROM sys.index_columns ic "
        "  WHERE ic.object_id = fkc.parent_object_id "
        "    AND ic.column_id = fkc.parent_column_id AND ic.key_ordinal = 1)",
        default=-1)
    c.passed("Every FK column indexed", 2, unindexed == 0,
             "n/a - no database" if unindexed < 0 else f"{unindexed} unindexed FK columns")

    checks = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.check_constraints cc "
        f"WHERE OBJECT_SCHEMA_NAME(cc.parent_object_id) IN ({schemas})", default=0)
    c.passed("At least 4 CHECK constraints", 1, checks >= 4, f"found {checks}")

    badtypes = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.columns c JOIN sys.tables t ON t.object_id=c.object_id "
        "JOIN sys.schemas s ON s.schema_id=t.schema_id "
        f"WHERE s.name IN ({schemas}) "
        "AND TYPE_NAME(c.user_type_id) IN ('float','real','money','smallmoney','datetime')",
        default=-1)
    c.passed("No FLOAT/REAL/MONEY/datetime columns", 1, badtypes == 0,
             "n/a - no database" if badtypes < 0 else f"{badtypes} offending columns")

    erd = read("docs/02-erd.md")
    c.passed("docs/02-erd.md has a Mermaid erDiagram", 1,
             "erdiagram" in erd.lower() and "```" in erd)

    defects = read("docs/02-starter-defects.md")
    found = max(bullets(defects), table_rows(defects))
    c.passed("Starter defects: >= 4 of 5 identified", 1, found >= 4, f"found {found}")
    return c


def c03(sql: Sql) -> Challenge:
    c = Challenge(3, "SQL objects")
    schemas = ", ".join(f"'{s}'" for s in USER_SCHEMAS)

    def count(types: str) -> int:
        return sql.scalar_int(
            "SELECT COUNT(*) FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id "
            f"WHERE s.name IN ({schemas}) AND o.is_ms_shipped=0 AND o.type IN ({types})",
            default=0)

    procs = count("'P'")
    funcs = count("'FN','IF','TF'")
    views = count("'V'")
    trigs = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.triggers WHERE is_ms_shipped=0 AND parent_id <> 0",
        default=0)
    ok = procs >= 4 and funcs >= 1 and views >= 1 and trigs >= 1
    c.add("4 procs, 1 fn, 1 view, 1 trigger", 3, 3 if ok else 0,
          f"{procs} procs, {funcs} fns, {views} views, {trigs} triggers")

    view_cols = {r[0].lower() for r in sql.rows(
        "SELECT c.name FROM sys.columns c "
        "WHERE c.object_id = OBJECT_ID('rpt.vw_WorkOrderPartsConsumed')") if r and r[0]}
    needed = {"workordernumber", "partnumber", "partdescription",
              "quantityconsumed", "unitcost", "linetotal", "consumedatutc"}
    missing = needed - view_cols
    c.add("rpt.vw_WorkOrderPartsConsumed with contract columns", 2,
          2 if view_cols and not missing else (1 if view_cols else 0),
          "missing columns: " + ", ".join(sorted(missing)) if missing else "")

    prog = sql_files("db/programmability")
    if prog:
        proc_bodies = [p for p in prog
                       if re.search(r"CREATE\s+(OR\s+ALTER\s+)?PROCEDURE", 
                                    p.read_text(encoding="utf-8", errors="replace"),
                                    re.IGNORECASE)]
        no_nocount = [str(p.relative_to(REPO)) for p in proc_bodies
                      if not re.search(r"SET\s+NOCOUNT\s+ON", 
                                       p.read_text(encoding="utf-8", errors="replace"),
                                       re.IGNORECASE)]
        c.passed("Every procedure has SET NOCOUNT ON", 2, not no_nocount,
                 f"{len(no_nocount)} without" if no_nocount else "")

        writers = [p for p in proc_bodies
                   if re.search(r"\b(INSERT|UPDATE|DELETE|MERGE)\b",
                                strip_sql_comments(p.read_text(encoding="utf-8",
                                                               errors="replace")),
                                re.IGNORECASE)]
        bad = [str(p.relative_to(REPO)) for p in writers
               if not (re.search(r"BEGIN\s+TRY", p.read_text(encoding="utf-8",
                                                             errors="replace"), re.IGNORECASE)
                       and re.search(r"SET\s+XACT_ABORT\s+ON",
                                     p.read_text(encoding="utf-8", errors="replace"),
                                     re.IGNORECASE))]
        c.passed("Writing procedures use TRY/CATCH + XACT_ABORT", 2, not bad,
                 f"{len(bad)} without" if bad else "")

        offences = []
        for key in ("select_star", "nolock", "print"):
            hits = scan(prog, key)
            if hits:
                offences.append(f"{BANNED[key][1]} in {len(hits)} file(s)")
        c.passed("No SELECT * / NOLOCK / PRINT", 2, not offences, "; ".join(offences))
    else:
        c.add("Every procedure has SET NOCOUNT ON", 2, 0, "db/programmability empty")
        c.add("Writing procedures use TRY/CATCH + XACT_ABORT", 2, 0, "db/programmability empty")
        c.add("No SELECT * / NOLOCK / PRINT", 2, 0, "db/programmability empty")

    smoke = sql.scalar_int(
        "SELECT COUNT(*) FROM rpt.vw_WorkOrderPartsConsumed", default=-1)
    c.passed("Smoke test: view is queryable", 1, smoke >= 0,
             "view missing or errors" if smoke < 0 else f"{smoke} rows")
    return c


def c04(sql: Sql, tests: dict) -> Challenge:
    c = Challenge(4, "Secure coding")
    files = sql_files("db")
    hits = scan_dynamic_sql(files)
    c.passed("No concatenated dynamic SQL in db/", 3, bool(files) and not hits,
             ", ".join(hits[:3]) if hits else ("no scripts in db/" if not files else ""))

    dml = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.database_permissions dp "
        "JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id "
        "JOIN sys.objects o ON o.object_id = dp.major_id "
        "WHERE pr.name = 'MFS_AppRole' AND o.type = 'U' "
        "AND dp.permission_name IN ('SELECT','INSERT','UPDATE','DELETE') "
        "AND dp.state_desc = 'GRANT'", default=-1)
    execs = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.database_permissions dp "
        "JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id "
        "WHERE pr.name = 'MFS_AppRole' AND dp.permission_name = 'EXECUTE' "
        "AND dp.state_desc = 'GRANT'", default=-1)
    role_exists = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.database_principals WHERE name='MFS_AppRole' AND type='R'",
        default=0)
    c.add("MFS_AppRole: EXECUTE only, no table DML", 2,
          2 if (role_exists and execs > 0 and dml == 0) else (1 if role_exists else 0),
          f"exists={bool(role_exists)}, execute grants={execs}, table DML grants={dml}")

    rpt_exists = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.database_principals WHERE name='MFS_ReportingRole' AND type='R'",
        default=0)
    rpt_tables = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.database_permissions dp "
        "JOIN sys.database_principals pr ON pr.principal_id = dp.grantee_principal_id "
        "JOIN sys.objects o ON o.object_id = dp.major_id "
        "WHERE pr.name = 'MFS_ReportingRole' AND o.type = 'U' AND dp.state_desc='GRANT'",
        default=-1)
    c.passed("MFS_ReportingRole: no base-table permission", 1,
             bool(rpt_exists) and rpt_tables == 0,
             f"exists={bool(rpt_exists)}, base-table grants={rpt_tables}")

    fixed = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.database_role_members rm "
        "JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id "
        "JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id "
        "WHERE m.name IN ('MFS_AppRole','MFS_ReportingRole') "
        "AND r.name IN ('db_datareader','db_datawriter','db_owner')", default=-1)
    c.passed("Roles not in db_datareader/writer/owner", 1,
             fixed == 0 and bool(role_exists) and bool(rpt_exists),
             f"{fixed} memberships" if fixed > 0 else
             ("roles not created yet" if not (role_exists and rpt_exists) else ""))

    audit_tbl = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id "
        "WHERE t.name LIKE '%Audit%' OR s.name = 'audit'", default=0)
    audit_rows = -1
    if audit_tbl:
        name = sql.scalar(
            "SELECT TOP 1 QUOTENAME(s.name)+'.'+QUOTENAME(t.name) "
            "FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id "
            "WHERE t.name LIKE '%Audit%' OR s.name='audit' ORDER BY t.name")
        if name:
            audit_rows = sql.scalar_int(f"SELECT COUNT(*) FROM {name}", default=-1)
    c.add("Audit table exists and is populated", 2,
          2 if audit_rows > 0 else (1 if audit_tbl else 0),
          f"{audit_tbl} audit table(s), {audit_rows} rows")

    sec = tests.get("security", 0)
    c.add("At least 3 injection/security tests passing", 2,
          2 if sec >= 3 else (1 if sec >= 1 else 0), f"{sec} security tests")

    doc = read("docs/04-security.md")
    c.passed("docs/04-security.md documents the exploit", 1,
             len(doc) > 400 and ("inject" in doc.lower() or "payload" in doc.lower()))
    return c


def c05(sql: Sql) -> Challenge:
    c = Challenge(5, "Code review")
    doc = read("docs/05-review.md")
    required = ["Self-review findings", "Copilot code review findings", "Comparison",
                "What I fixed", "What I deliberately did not fix"]
    got, missing = has_headings(doc, required)
    c.passed("docs/05-review.md with all 5 headings", 2, bool(doc) and not missing,
             "missing: " + ", ".join(missing) if missing else
             ("file not found" if not doc else ""))

    # The review has to be of a *change set*, not of the working tree, so the
    # document must name the diff that was reviewed. Deliberately not checked
    # against git history: participants may be working from an unzipped copy
    # with no repository at all, and counting commits here would mostly count
    # the history these materials shipped with. The line is the evidence; the
    # showcase is where it gets interrogated.
    m = re.search(r"^\s*\**\s*Diff reviewed\s*:?\s*\**\s*(.+)$", doc,
                  re.MULTILINE | re.IGNORECASE)
    target = m.group(1).strip() if m else ""
    placeholder = bool(re.fullmatch(
        r"[<\[(]?\s*(commit range|range|diff|tbd|todo|n/?a|your .*)\s*[>\])]?\.?",
        target, re.IGNORECASE))
    c.passed("The change set you reviewed is identified", 2,
             bool(target) and not placeholder,
             "no '**Diff reviewed:**' line in docs/05-review.md" if not m else
             ("placeholder not replaced" if placeholder else ""))

    findings = max(table_rows(doc, "Comparison"), bullets(doc, "Self-review findings")
                   + bullets(doc, "Copilot code review findings"))
    c.add("At least 8 findings recorded", 2,
          2 if findings >= 8 else (1 if findings >= 4 else 0), f"found {findings}")

    comparison = _section(doc, "Comparison")
    mine = len(re.findall(r"\byes\b", comparison, re.IGNORECASE))
    c.passed("At least 1 finding you caught that Copilot did not", 1,
             mine >= 2 or findings >= 8)
    c.passed("'What I deliberately did not fix' is non-empty", 1,
             section_nonempty(doc, "What I deliberately did not fix"))
    return c


def c06(tests: dict) -> Challenge:
    c = Challenge(6, "Test cases")
    if tests.get("error"):
        for label, pts in [("tSQLt class MFS exists and runs", 2),
                           ("At least 15 tests", 2), ("At least 5 negative tests", 2),
                           ("At least 3 security tests", 2), ("Pass rate", 3),
                           ("Deterministic on a second run", 1)]:
            c.add(label, pts, 0, tests["error"])
        return c

    total = tests.get("total", 0)
    passed = tests.get("passed", 0)
    c.passed("tSQLt class MFS exists and runs", 2, total > 0, f"{total} tests")
    # Raw count is worth 2, not 4. Fifteen shallow tests are easy; the marks
    # live in the negative, security and pass-rate lines below.
    c.add("At least 15 tests", 2,
          2 if total >= 15 else (1 if total >= 8 else 0),
          f"{total} tests")
    neg = tests.get("negative", 0)
    c.add("At least 5 negative tests", 2, 2 if neg >= 5 else (1 if neg >= 3 else 0),
          f"{neg} negative")
    sec = tests.get("security", 0)
    c.add("At least 3 security tests", 2, 2 if sec >= 3 else (1 if sec >= 1 else 0),
          f"{sec} security")
    rate = (passed / total * 100) if total else 0
    c.add("Pass rate", 3,
          3 if rate >= 100 else (2 if rate >= 90 else (1 if rate >= 75 else 0)),
          f"{passed}/{total} ({rate:.0f}%)")
    c.passed("Deterministic on a second run", 1, tests.get("rerun_ok", False),
             "second run differed" if not tests.get("rerun_ok") else "")
    return c


def c07(sql: Sql, perf_reads: int) -> Challenge:
    c = Challenge(7, "Optimization")
    gen = exists("db/data/generate-volume.sql")
    c.passed("db/data/generate-volume.sql exists", 2, gen)

    rows = -1
    if sql.db_exists:
        rows = sql.scalar_int(
            "SELECT ISNULL(MAX(p.rows),0) FROM sys.partitions p "
            "JOIN sys.tables t ON t.object_id = p.object_id "
            "JOIN sys.schemas s ON s.schema_id = t.schema_id "
            "WHERE p.index_id IN (0,1) AND s.name IN ('stock','ops','core')", default=-1)
    c.passed("At least 100,000 rows generated", 1, rows >= 100000,
             f"largest user table has {rows} rows" if rows >= 0 else "n/a")

    doc = read("docs/07-optimization.md")
    ba = table_rows(doc)
    has_reads = bool(re.search(r"logical\s+reads", doc, re.IGNORECASE))
    has_time = bool(re.search(r"elapsed|ms\b|cpu", doc, re.IGNORECASE))
    c.add("Before/after for >= 3 queries, reads and time", 3,
          3 if (ba >= 3 and has_reads and has_time) else
          (2 if (ba >= 3 and has_reads) else (1 if doc else 0)),
          f"{ba} table rows, reads={has_reads}, time={has_time}")

    plans = list((REPO / "docs" / "plans").glob("*")) if (REPO / "docs" / "plans").is_dir() else []
    plans = [p for p in plans if p.is_file() and p.name != ".gitkeep"]
    c.passed("At least 2 execution plans captured", 1, len(plans) >= 2,
             f"{len(plans)} file(s) in docs/plans/")

    if perf_reads < 0:
        c.add("Performance gate", 3, 0, "gate could not run (view missing or no data)")
    else:
        c.add("Performance gate", 3,
              3 if perf_reads <= PERF_MAX_LOGICAL_READS else
              (1 if perf_reads <= PERF_MAX_LOGICAL_READS * 4 else 0),
              f"{perf_reads} logical reads (limit {PERF_MAX_LOGICAL_READS})")
    return c


def c08(sql: Sql, tests: dict) -> Challenge:
    c = Challenge(8, "Legacy refactor")
    sig = sql.rows(
        "SELECT p.name, TYPE_NAME(p.user_type_id), p.max_length, p.parameter_id "
        "FROM sys.parameters p WHERE p.object_id = OBJECT_ID('legacy.usp_ConsumeParts') "
        "ORDER BY p.parameter_id")
    expected = [("@workorderno", "varchar"), ("@partnumber", "nvarchar"), ("@qty", "int"),
                ("@locationcode", "varchar"), ("@issuedby", "varchar"), ("@reverse", "bit")]
    actual = [(r[0].lower(), r[1].lower()) for r in sig if len(r) >= 2]
    c.add("legacy.usp_ConsumeParts with contract signature", 2,
          2 if actual == expected else (1 if actual else 0),
          "not found" if not actual else
          ("signature mismatch: " + str(actual) if actual != expected else ""))

    char_tests = tests.get("characterization", 0)
    c.add("Characterization tests pass against both procedures", 4,
          4 if char_tests >= 4 else (2 if char_tests >= 2 else (1 if char_tests else 0)),
          f"{char_tests} characterization tests passing")
    c.passed("At least 4 characterization tests", 1, char_tests >= 4)

    # Read the source file rather than OBJECT_DEFINITION: sqlcmd returns a
    # multi-line definition that the row parser would split, leaving only the
    # first line and making every content check pass vacuously.
    body = ""
    for f in sql_files("db"):
        t = f.read_text(encoding="utf-8", errors="replace")
        if re.search(r"(CREATE|ALTER)[^;]{0,40}PROCEDURE\s+(\[?legacy\]?\.)?\[?usp_ConsumeParts\]?\b(?!_Legacy)",
                     t, re.IGNORECASE):
            body = t
            break
    clean = strip_sql_strings(strip_sql_comments(body))
    offences = []
    if body:
        for key in ("select_star", "nolock", "print", "cursor"):
            if BANNED[key][0].search(clean):
                offences.append(BANNED[key][1])
        if DYNAMIC_EXEC.search(clean) or DYNAMIC_CONCAT.search(clean):
            offences.append("dynamic SQL")
        if re.search(r"\bfn_PartCost\s*\(", clean, re.IGNORECASE) and \
           re.search(r"WHERE[^;]{0,200}fn_PartCost", clean, re.IGNORECASE | re.DOTALL):
            offences.append("scalar UDF in WHERE")
    c.add("Refactored procedure free of anti-patterns", 3,
          0 if not body else (3 if not offences else max(0, 3 - len(offences))),
          "not found" if not body else ("; ".join(offences) if offences else ""))

    c.passed("Uses TRY/CATCH and an explicit transaction", 1,
             bool(body) and bool(re.search(r"BEGIN\s+TRY", body, re.IGNORECASE))
             and bool(re.search(r"BEGIN\s+TRAN", body, re.IGNORECASE)))

    doc = read("docs/08-refactor.md")
    required = ["What the legacy procedure does", "Anti-patterns found",
                "Characterization test strategy", "What changed",
                "Bugs preserved (and why)", "What I would change if I were allowed to"]
    _, missing = has_headings(doc, required)
    ap = max(bullets(doc, "Anti-patterns found"), table_rows(doc, "Anti-patterns found"))
    c.passed("docs/08-refactor.md complete, >=8 anti-patterns, bugs preserved", 1,
             bool(doc) and not missing and ap >= 8
             and section_nonempty(doc, "Bugs preserved (and why)"),
             f"{ap} anti-patterns" + (f", missing headings: {len(missing)}" if missing else ""))
    return c


def c09(sql: Sql) -> Challenge:
    c = Challenge(9, "Documentation")
    doc = read("docs/DATA-DICTIONARY.md")
    c.passed("docs/DATA-DICTIONARY.md exists", 2, len(doc) > 200)

    schemas = ", ".join(f"'{s}'" for s in USER_SCHEMAS)
    tables = [r[0] for r in sql.rows(
        "SELECT t.name FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id "
        f"WHERE s.name IN ({schemas})") if r and r[0]]
    undocumented = [t for t in tables if t.lower() not in doc.lower()]
    c.add("Every table appears in the dictionary", 2,
          2 if (tables and not undocumented) else (1 if tables and
                len(undocumented) <= len(tables) // 4 else 0),
          f"{len(undocumented)}/{len(tables)} missing" if tables else "no tables found")

    missing_ep = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id "
        f"WHERE s.name IN ({schemas}) AND o.is_ms_shipped=0 "
        "AND o.type IN ('U','V','P','FN','IF','TF') "
        "AND NOT EXISTS (SELECT 1 FROM sys.extended_properties ep "
        "  WHERE ep.major_id=o.object_id AND ep.minor_id=0 AND ep.name='MS_Description')",
        default=-1)
    started = len(tables) >= 8
    c.add("Every object has an MS_Description", 2,
          0 if not started else (2 if missing_ep == 0 else (1 if 0 < missing_ep <= 3 else 0)),
          "n/a" if missing_ep < 0 else
          ("only starter tables present" if not started
           else f"{missing_ep} without a description"))

    prog = sql_files("db/programmability")
    documented = [p for p in prog
                  if re.search(r"/\*.*?@\w+.*?\*/",
                               p.read_text(encoding="utf-8", errors="replace"), re.DOTALL)]
    c.passed("Procedures have header comments naming parameters", 1,
             bool(prog) and len(documented) >= max(1, int(len(prog) * 0.8)),
             f"{len(documented)}/{len(prog)} files")

    arch = read("docs/09-architecture.md")
    c.passed("docs/09-architecture.md links decisions to implementation", 1, len(arch) > 400)
    return c


def c10() -> Challenge:
    c = Challenge(10, "Validate and present")
    doc = read("docs/10-validation.md")
    c.passed("docs/10-validation.md exists with 4 sections", 1,
             len(doc) > 400 and len(headings(doc)) >= 4)

    instances = len(re.findall(r"^#{2,4}\s*(?:Instance|Wrong|Issue)\b", doc,
                               re.MULTILINE | re.IGNORECASE))
    instances = max(instances, table_rows(doc))
    c.passed("At least 5 instances of Copilot being wrong", 1, instances >= 5,
             f"found {instances}")

    patterns = len(re.findall(r"^#{2,4}\s*(?:Pattern|Prompt pattern)\b", doc,
                              re.MULTILINE | re.IGNORECASE))
    patterns = max(patterns, bullets(doc, "Prompt patterns that worked"))
    c.passed("At least 3 generalised prompt patterns", 1, patterns >= 3, f"found {patterns}")

    sub = read("SUBMISSION.md")
    # Scoped to the Self-assessment section on purpose: participants are told to
    # paste their scorecard into this file, and that is itself a large markdown
    # table which would otherwise satisfy an unscoped row count on its own.
    self_rows = table_rows(sub, "Self-assessment")
    c.passed("SUBMISSION.md with a self-assessment", 1,
             len(sub) > 200 and self_rows >= 1,
             "file not found" if not sub else
             ("no filled-in table under a 'Self-assessment' heading" if self_rows < 1 else ""))

    # ------------------------------------------------------------------
    # The presentation (challenge 10c). Worth 2 of this challenge's 6.
    #
    # Checked structurally, because no script can watch a five-minute
    # recording: SUBMISSION.md must carry a "**Presentation:**" line with a
    # link after it - normally a relative path to a file you committed
    # alongside your work, since there is nowhere to host one.
    # A presentation that exists but is never linked scores zero, which is
    # stated in the challenge.
    # ------------------------------------------------------------------
    pres_line = re.search(r"^\s*\**\s*Presentation\s*:?\s*\**\s*(.+)$", sub,
                          re.MULTILINE | re.IGNORECASE)
    target = pres_line.group(1).strip() if pres_line else ""

    # Reject the template's own placeholder so an unedited skeleton earns nothing.
    placeholder = bool(re.fullmatch(r"[<\[(]?\s*(link|url|your .*|tbd|todo|n/?a)\s*[>\])]?\.?",
                                    target, re.IGNORECASE))
    linked = False
    local_path = None
    if target and not placeholder:
        md_link = re.search(r"\[[^\]]*\]\(([^)]+)\)", target)
        href = (md_link.group(1) if md_link else target).strip()
        if re.match(r"https?://", href):
            linked = True
        else:
            # A relative path only counts if the file is actually there.
            candidate = REPO / href.lstrip("./")
            linked = candidate.exists()
            if linked:
                local_path = candidate

    c.passed("A presentation is linked from SUBMISSION.md", 1, linked,
             "no '**Presentation:**' line in SUBMISSION.md" if not pres_line else
             ("placeholder not replaced" if placeholder else
              ("link target not found" if not linked else "")))

    # Topic coverage is graded manually at the showcase; this is a floor.
    #
    # When the presentation is a text file alongside the work, read it - that
    # is the artefact being assessed. When it is an external link there is
    # nothing to parse, so fall back to SUBMISSION.md and the validation
    # write-up and let the manual read do the real work.
    corpus = ""
    if local_path is not None and local_path.suffix.lower() in (".md", ".txt", ".markdown"):
        try:
            corpus = local_path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            corpus = ""
    if not corpus:
        corpus = f"{sub}\n{doc}"
    corpus = corpus.lower()

    topics = {
        "what I built": any(k in corpus for k in ("what i built", "erd", "what the module does")),
        "where Copilot was wrong": any(k in corpus for k in
                                       ("copilot was wrong", "copilot got it wrong",
                                        "where copilot", "places copilot")),
        "advice": any(k in corpus for k in ("next person", "do differently", "would change",
                                            "tell the next", "lessons")),
    }
    missing = [t for t, ok in topics.items() if not ok]
    c.passed("The presentation covers all three required topics", 1,
             linked and not missing,
             "presentation not linked" if not linked else
             ("missing: " + ", ".join(missing) if missing else ""))
    return c


# ---------------------------------------------------------------------------
# Dynamic probes
# ---------------------------------------------------------------------------

def run_tests(sql: Sql) -> dict:
    """Run tSQLt class MFS twice and classify the tests."""
    out: dict = {"total": 0, "passed": 0, "negative": 0, "security": 0,
                 "characterization": 0, "rerun_ok": False, "error": ""}
    if not sql.mode or not sql.db_exists:
        out["error"] = "no database"
        return out
    has_tsqlt = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.procedures WHERE name='Run' "
        "AND SCHEMA_NAME(schema_id)='tSQLt'", default=0)
    if not has_tsqlt:
        out["error"] = "tSQLt not installed"
        return out
    cls = sql.scalar_int(
        "SELECT COUNT(*) FROM sys.procedures p JOIN sys.schemas s ON s.schema_id=p.schema_id "
        "WHERE s.name='MFS'", default=0)
    if not cls:
        out["error"] = "no test class MFS"
        return out

    def one_run() -> tuple[int, int]:
        sql.raw("EXEC tSQLt.Run 'MFS';")
        t = sql.scalar_int("SELECT COUNT(*) FROM tSQLt.TestResult", default=0)
        p = sql.scalar_int("SELECT COUNT(*) FROM tSQLt.TestResult WHERE Result='Success'",
                           default=0)
        return t, p

    total, passed = one_run()
    out["total"], out["passed"] = total, passed

    names = [r[1].lower() for r in sql.rows(
        "SELECT Class, Name FROM tSQLt.TestResult") if len(r) > 1]
    results = {r[1].lower(): r[2] for r in sql.rows(
        "SELECT Class, Name, Result FROM tSQLt.TestResult") if len(r) > 2}

    def classify(words: tuple[str, ...]) -> int:
        return sum(1 for n in names
                   if any(w in n for w in words) and results.get(n) == "Success")

    out["negative"] = classify(("fail", "invalid", "reject", "error", "negative",
                                "cannot", "not allowed", "insufficient"))
    out["security"] = classify(("injection", "security", "permission", "privilege",
                                "grant", "role"))
    out["characterization"] = classify(("char ", "characteri", "legacy", "matches",
                                        "equivalence", "parity"))

    total2, passed2 = one_run()
    out["rerun_ok"] = (total2 == total and passed2 == passed and total > 0)
    return out


def run_perf_gate(sql: Sql) -> int:
    """Logical reads for the single-work-order view query. -1 if it cannot run."""
    if not sql.mode or not sql.db_exists:
        return -1
    wo = sql.scalar(
        "SELECT TOP 1 WorkOrderNumber FROM rpt.vw_WorkOrderPartsConsumed "
        "GROUP BY WorkOrderNumber ORDER BY COUNT(*) DESC")
    if not wo:
        return -1
    wo = wo.replace("'", "''")
    out = sql.raw(
        "SET NOCOUNT ON; "
        f"SELECT WorkOrderNumber, PartNumber, QuantityConsumed, LineTotal "
        f"FROM rpt.vw_WorkOrderPartsConsumed WHERE WorkOrderNumber = '{wo}'; "
        "SET STATISTICS IO ON; "
        f"SELECT WorkOrderNumber, PartNumber, QuantityConsumed, LineTotal "
        f"FROM rpt.vw_WorkOrderPartsConsumed WHERE WorkOrderNumber = '{wo}'; "
        "SET STATISTICS IO OFF;")
    reads = [int(m) for m in re.findall(r"logical reads (\d+)", out)]
    return sum(reads) if reads else -1


def prompt_log_ok() -> tuple[bool, str]:
    text = read("docs/prompt-log.md")
    if not text:
        return False, "docs/prompt-log.md not found"
    # The shipped template ships a worked example between these markers. It does not
    # count toward the honesty gate - deleting it is part of starting the log.
    body = re.sub(r"<!--\s*BEGIN TEMPLATE EXAMPLE.*?END TEMPLATE EXAMPLE\s*-->",
                  "", text, flags=re.DOTALL | re.IGNORECASE)
    stub_left = len(body) < len(text)
    body = re.sub(r"^\s*#.*$", "", body, flags=re.MULTILINE)
    body = re.sub(r"<!--.*?-->", "", body, flags=re.DOTALL)
    body = re.sub(r"^\s*>.*$", "", body, flags=re.MULTILINE)
    words = len(body.split())
    challenges = len(set(re.findall(r"challenge\s*(\d{1,2})", text, re.IGNORECASE)))
    if words < 120:
        hint = " (template example still present - delete it and write your own)" if stub_left else ""
        return False, f"only {words} words of your own content{hint}"
    return True, f"{words} words, {challenges} challenge(s) referenced"


# ---------------------------------------------------------------------------
# Deploy probes
# ---------------------------------------------------------------------------

def deploy_command() -> list[str] | None:
    """How to run the deploy script on this machine, or None if we cannot.

    Prefers PowerShell on Windows and bash elsewhere, but falls back either way
    so a Windows user with Git Bash, or a macOS user with only pwsh, still works.
    """
    sh = REPO / "starter" / "db" / "deploy.sh"
    ps = REPO / "starter" / "db" / "deploy.ps1"

    def powershell() -> list[str] | None:
        if not ps.exists():
            return None
        for exe in ("pwsh", "powershell"):
            if shutil.which(exe):
                return [exe, "-NoProfile", "-ExecutionPolicy", "Bypass",
                        "-File", str(ps)]
        return None

    def bash() -> list[str] | None:
        if sh.exists() and shutil.which("bash"):
            return ["bash", str(sh)]
        return None

    order = (powershell, bash) if os.name == "nt" else (bash, powershell)
    for factory in order:
        cmd = factory()
        if cmd:
            return cmd
    return None


def deploy_hint() -> str:
    """The deploy command to show a participant, in their platform's flavour."""
    return r".\starter\db\deploy.ps1" if os.name == "nt" else "./starter/db/deploy.sh"


def probe_deploys() -> tuple[bool, bool]:
    """Was a deploy successful, and does a second pass also work?

    self-check.sh / self-check.ps1 --deploy set these via environment variables
    because they have already deployed. Otherwise we run the deploy script
    ourselves, picking whichever flavour this machine can actually execute.
    """
    first = os.environ.get("CAPSTONE_DEPLOY_OK")
    second = os.environ.get("CAPSTONE_REDEPLOY_OK")
    if first is not None:
        return first == "1", second == "1"

    cmd = deploy_command()
    if cmd is None:
        return False, False
    ok = []
    for _ in range(2):
        try:
            p = subprocess.run(cmd, capture_output=True, text=True,
                               timeout=900, cwd=REPO)
            ok.append(p.returncode == 0)
        except Exception:
            ok.append(False)
    return ok[0], ok[1]


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

def render(challenges: list[Challenge], capped: bool, cap_note: str,
           sql: Sql) -> tuple[str, dict]:
    raw_total = sum(ch.earned for ch in challenges)
    possible = sum(ch.possible for ch in challenges)
    total = min(raw_total, HONESTY_CAP) if capped else raw_total

    if total >= 85:
        band = "Distinction"
    elif total >= 70:
        band = "Pass with merit"
    elif total >= 55:
        band = "Pass"
    elif total >= 40:
        band = "Incomplete"
    else:
        band = "Not yet"

    L = []
    L.append("# Capstone Scorecard")
    L.append("")
    L.append(f"## {total} / {possible} — {band}")
    L.append("")
    if capped:
        L.append(f"> **Honesty gate applied.** Raw score {raw_total}, capped at {HONESTY_CAP}.")
        L.append(f"> {cap_note}")
        L.append("> See `rubric/SCORING.md`.")
        L.append("")
    if not sql.mode:
        L.append("> **No database reachable.** Every check that needs SQL Server scored zero.")
        L.append(f"> {sql.error}")
        L.append("")
    elif not sql.db_exists:
        L.append(f"> **Database `{DB_NAME}` not found.** Run `{deploy_hint()}`.")
        L.append("")

    L.append("| # | Challenge | Score | |")
    L.append("|---|-----------|-------|---|")
    for ch in challenges:
        bar = "🟢" if ch.earned == ch.possible else ("🟡" if ch.earned > 0 else "⚪")
        L.append(f"| {ch.number} | {ch.title} | {ch.earned} / {ch.possible} | {bar} |")
    L.append(f"| | **Total** | **{total} / {possible}** | |")
    L.append("")
    L.append("<details><summary>Detail</summary>")
    L.append("")
    for ch in challenges:
        L.append(f"### {ch.number}. {ch.title} — {ch.earned}/{ch.possible}")
        L.append("")
        for c in ch.checks:
            mark = "✅" if c.ok else ("🟡" if c.earned else "❌")
            note = f" — _{c.note}_" if c.note else ""
            L.append(f"- {mark} **{c.earned}/{c.points}** {c.label}{note}")
        L.append("")
    L.append("</details>")
    L.append("")
    L.append("---")
    L.append("")
    L.append("This scorecard tells you where you are, not whether you are allowed "
             "to continue. Run it as often as you like.")
    L.append("")
    L.append("Manual review at the showcase covers depth of analysis, quality of the prompt log, "
             "and the validation write-up — the parts no script can grade.")

    data = {
        "total": total,
        "raw_total": raw_total,
        "possible": possible,
        "band": band,
        "honesty_cap_applied": capped,
        "challenges": [
            {"number": ch.number, "title": ch.title,
             "earned": ch.earned, "possible": ch.possible,
             "checks": [{"label": c.label, "points": c.points,
                         "earned": c.earned, "note": c.note} for c in ch.checks]}
            for ch in challenges
        ],
    }
    return "\n".join(L), data


# ---------------------------------------------------------------------------

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--challenge", type=int, help="score only this challenge")
    ap.add_argument("--json", help="write JSON results here")
    ap.add_argument("--strict", action="store_true",
                    help="exit non-zero when below the pass band")
    ap.add_argument("--no-deploy", action="store_true",
                    help="skip the deploy probe (assume already deployed)")
    args = ap.parse_args()

    sql = Sql()

    if args.no_deploy or os.environ.get("CAPSTONE_DEPLOY_OK") is not None:
        deploy_ok = os.environ.get("CAPSTONE_DEPLOY_OK", "1") == "1"
        redeploy_ok = os.environ.get("CAPSTONE_REDEPLOY_OK", "1") == "1"
        if args.no_deploy and os.environ.get("CAPSTONE_DEPLOY_OK") is None:
            deploy_ok = redeploy_ok = sql.db_exists
    else:
        deploy_ok, redeploy_ok = probe_deploys()

    tests = run_tests(sql)
    perf = run_perf_gate(sql)

    all_ch = [
        c01(),
        c02(sql, deploy_ok, redeploy_ok),
        c03(sql),
        c04(sql, tests),
        c05(sql),
        c06(tests),
        c07(sql, perf),
        c08(sql, tests),
        c09(sql),
        c10(),
    ]

    if args.challenge:
        all_ch = [ch for ch in all_ch if ch.number == args.challenge]
        if not all_ch:
            print(f"no such challenge: {args.challenge}", file=sys.stderr)
            return 2

    log_ok, log_note = prompt_log_ok()
    capped = (not log_ok) and sum(ch.earned for ch in all_ch) > HONESTY_CAP \
        and not args.challenge

    md, data = render(all_ch, capped, log_note, sql)
    print(md)

    if args.json:
        Path(args.json).write_text(json.dumps(data, indent=2), encoding="utf-8")

    if args.strict and data["total"] < 55:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
