"""Creates the keynest database by running the SQL files in sql/ in order.
Understands DELIMITER lines, so triggers and procedures load correctly.

    python setup_db.py
"""
import glob
import os
import sys

import mysql.connector

import config


def strip_comment(line):
    """Remove a trailing '-- comment' from one line (ignores '--' inside quotes)."""
    quote = None
    for i, ch in enumerate(line):
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"', "`"):
            quote = ch
        elif ch == "-" and line[i:i + 2] == "--":
            return line[:i]
    return line


def statements(text):
    """Split a SQL script into statements, honouring DELIMITER commands."""
    delim, buf = ";", []
    for line in text.splitlines():
        s = line.strip()
        if s.upper().startswith("DELIMITER "):
            delim = s.split(None, 1)[1].strip()
            continue
        if not buf and (not s or s.startswith("--")):
            continue
        buf.append(line)
        # a statement ends at a line whose code (comment removed) ends with the delimiter
        code = "\n".join(strip_comment(x) for x in buf).rstrip()
        if code.endswith(delim):
            yield code[: -len(delim)].strip()
            buf = []
    tail = "\n".join(buf).strip()
    if tail:
        yield tail


def connect(**extra):
    kw = dict(user=config.DB_USER, password=config.DB_PASSWORD, autocommit=True, **extra)
    if config.DB_SOCKET:
        kw["unix_socket"] = config.DB_SOCKET
    else:
        kw.update(host=config.DB_HOST, port=config.DB_PORT)
    return mysql.connector.connect(**kw)


def main():
    try:
        conn = connect()
    except mysql.connector.Error as e:
        if e.errno == 1045:
            raise SystemExit(
                f"MySQL rejected the login for user '{config.DB_USER}'. "
                "Set KEYNEST_DB_PASSWORD to your MySQL password in this terminal and try again."
            ) from e
        raise SystemExit(f"Cannot reach MySQL: {e}\nIs the MySQL service running?") from e

    cur = conn.cursor()
    base = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sql")
    for path in sorted(glob.glob(os.path.join(base, "0[1-5]_*.sql"))):
        n = 0
        with open(path, encoding="utf-8") as f:
            for stmt in statements(f.read()):
                try:
                    cur.execute(stmt)
                    while cur.nextset():
                        pass
                    n += 1
                except mysql.connector.Error as e:
                    print(f"\nERROR in {os.path.basename(path)}:\n{stmt[:300]}\n-> {e}")
                    sys.exit(1)
        print(f"ok  {os.path.basename(path):26s} ({n} statements)")
    print("\nDatabase 'keynest' is ready. Now run:  python app.py")


if __name__ == "__main__":
    main()
