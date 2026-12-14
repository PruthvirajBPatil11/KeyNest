import os

DB_HOST = os.environ.get("KEYNEST_DB_HOST", "localhost")
DB_PORT = int(os.environ.get("KEYNEST_DB_PORT", "3306"))
DB_USER = os.environ.get("KEYNEST_DB_USER", "root")
DB_PASSWORD = os.environ.get("KEYNEST_DB_PASSWORD", "")
DB_NAME = os.environ.get("KEYNEST_DB_NAME", "keynest")
# optional: connect through a unix socket instead of TCP (used by the test rig)
DB_SOCKET = os.environ.get("KEYNEST_DB_SOCKET", "") or None
