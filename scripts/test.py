#!/usr/bin/env python3
"""Run every test without requiring bash.

Usage:
    python scripts/test.py "-h localhost -U postgres"

The argument is passed to psql as connection options for a server where a
scratch database may be created. Only the Python standard library is used, so
the same command works on Linux, macOS, and Windows.
"""

from __future__ import annotations

import os
import pathlib
import re
import shlex
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATABASE = f"arabic_search_test_{os.getpid()}"


def executable(name: str) -> str:
    """Return an executable path, including Windows .cmd shims such as npm."""
    path = shutil.which(name)
    if path is None:
        raise SystemExit(f"required executable not found on PATH: {name}")
    return path


def run(command: list[str], *, cwd: pathlib.Path = ROOT) -> None:
    subprocess.run(command, cwd=cwd, check=True)


def run_filtered(command: list[str], pattern: str, *, cwd: pathlib.Path = ROOT) -> None:
    """Run a command and print only matching output lines, like grep did."""
    result = subprocess.run(
        command,
        cwd=cwd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    matcher = re.compile(pattern)
    for line in result.stdout.splitlines():
        if matcher.search(line):
            print(line)
    if result.returncode:
        if result.stdout:
            print(result.stdout, file=sys.stderr)
        raise subprocess.CalledProcessError(result.returncode, command)


def check_generated_files() -> None:
    git = shutil.which("git")
    if git is None:
        return
    inside = subprocess.run(
        [git, "-C", str(ROOT), "rev-parse", "--is-inside-work-tree"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    if inside.returncode:
        return
    diff = subprocess.run(
        [git, "-C", str(ROOT), "diff", "--quiet", "--", "sql", "js/src", "python"]
    )
    if diff.returncode == 1:
        raise SystemExit(
            "generated files are out of date: run scripts/generate.py and commit"
        )
    if diff.returncode:
        raise subprocess.CalledProcessError(diff.returncode, diff.args)


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    connection_text = " ".join(args)
    connection = shlex.split(connection_text, posix=os.name != "nt")
    psql = executable("psql")
    npm = executable("npm")

    run([sys.executable, "-I", str(ROOT / "scripts" / "generate.py")])
    check_generated_files()

    created = False
    try:
        run(
            [
                psql,
                *connection,
                "-X",
                "-q",
                "-c",
                f"CREATE DATABASE {DATABASE}",
            ]
        )
        created = True

        database_connection = [*connection, "-d", DATABASE]
        run(
            [
                psql,
                *database_connection,
                "-X",
                "-q",
                "-v",
                "ON_ERROR_STOP=1",
                "-f",
                str(ROOT / "sql" / "arabic_search.sql"),
            ]
        )
        sql_case_connection = " ".join(
            part for part in (connection_text, "-d", DATABASE) if part
        )
        run(
            [
                sys.executable,
                "-I",
                str(ROOT / "tests" / "run_sql_cases.py"),
                sql_case_connection,
            ]
        )
        run_filtered(
            [
                psql,
                *database_connection,
                "-X",
                "-v",
                "ON_ERROR_STOP=1",
                "-f",
                str(ROOT / "tests" / "search_test.sql"),
            ],
            r"ok |skip|FAIL|passed",
        )
        run(
            [
                psql,
                *database_connection,
                "-X",
                "-q",
                "-v",
                "ON_ERROR_STOP=1",
                "-f",
                str(ROOT / "sql" / "uninstall.sql"),
            ]
        )
    finally:
        if created:
            drop = subprocess.run(
                [
                    psql,
                    *connection,
                    "-X",
                    "-q",
                    "-c",
                    f"DROP DATABASE IF EXISTS {DATABASE}",
                ]
            )
            if drop.returncode and sys.exc_info()[0] is None:
                raise subprocess.CalledProcessError(drop.returncode, drop.args)

    run([sys.executable, "-I", str(ROOT / "python" / "test_cases.py")])
    run(
        [npm, "install", "--no-audit", "--no-fund", "--silent"],
        cwd=ROOT / "js",
    )
    run_filtered(
        [npm, "test", "--silent"],
        r"^(#|ℹ) (pass|fail)",
        cwd=ROOT / "js",
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
