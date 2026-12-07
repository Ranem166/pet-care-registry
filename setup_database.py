"""
Loads pet_care_registry_D3_full.sql into MySQL automatically.
Used on the hosting website (Railway), where MySQL Workbench is not available.

- It runs by itself when the server starts (see gunicorn.conf.py).
- It only loads the SQL if the database is still EMPTY, so your data is not
  deleted every time the server restarts.
- To reset everything back to the original sample data, set the variable
  RESET_DATABASE=yes on Railway, wait for the deploy, then delete the variable.

You can also run it by hand:  python setup_database.py
"""
import os

import pymysql
from dotenv import load_dotenv

load_dotenv()
SQL_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pet_care_registry_D3_full.sql")
DB_NAME = os.getenv("DB_NAME") or "pet_care_registry"


def connect():
    # No database is chosen here, because the database may not exist yet.
    return pymysql.connect(
        host=os.getenv("DB_HOST") or "127.0.0.1",
        port=int(os.getenv("DB_PORT") or 3306),
        user=os.getenv("DB_USER") or "root",
        password=os.getenv("DB_PASSWORD") or "",
        charset="utf8mb4",
        autocommit=True,
    )


def remove_line_comment(line):
    """Remove a '-- comment' at the end of a line (but not inside 'quoted text')."""
    in_quote = False
    for i, char in enumerate(line):
        if char == "'":
            in_quote = not in_quote
        elif not in_quote and line.startswith("--", i):
            return line[:i]
    return line


def split_statements(text):
    """Split the .sql file into single statements, the same way MySQL Workbench does,
    including the DELIMITER $$ ... DELIMITER ; blocks used for triggers."""
    statements, current, delimiter, in_comment = [], [], ";", False
    for line in text.splitlines():
        stripped = line.strip()
        if not in_comment and not stripped.startswith("/*"):
            line = remove_line_comment(line)
            stripped = line.strip()
        if in_comment:                                  # inside /* ... */
            if "*/" in stripped:
                in_comment = False
            continue
        if stripped.startswith("/*"):
            in_comment = "*/" not in stripped
            continue
        if not stripped or stripped.startswith("--"):
            continue
        if stripped.upper().startswith("DELIMITER "):
            delimiter = stripped.split()[1]
            continue
        current.append(line)
        if stripped.endswith(delimiter):
            statement = "\n".join(current).rstrip()[: -len(delimiter)].strip()
            if statement:
                statements.append(statement)
            current = []
    return statements


def database_is_ready(cursor):
    cursor.execute(
        "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = %s AND table_name = 'USER_ACCOUNT'",
        (DB_NAME,),
    )
    return cursor.fetchone()[0] > 0


def main():
    connection = connect()
    try:
        with connection.cursor() as cursor:
            reset = (os.getenv("RESET_DATABASE") or "").lower() in ("yes", "true", "1")
            if database_is_ready(cursor) and not reset:
                print("Database already set up - nothing to load.")
                return
            print("Loading", os.path.basename(SQL_FILE), "...")
            with open(SQL_FILE, encoding="utf-8") as sql_file:
                statements = split_statements(sql_file.read())
            for statement in statements:
                cursor.execute(statement)
                while cursor.nextset():  # skip the results of test SELECTs in the script
                    pass
            print(f"Done: {len(statements)} statements loaded into {DB_NAME}.")
    finally:
        connection.close()


if __name__ == "__main__":
    main()
