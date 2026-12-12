"""Create a staff login. Usage:  python create_staff.py <username>"""
import getpass
import os
import sys

import psycopg2
from dotenv import load_dotenv
from werkzeug.security import generate_password_hash

load_dotenv()

username = sys.argv[1] if len(sys.argv) > 1 else input("Staff username: ").strip()
password = os.environ.get("STAFF_PASSWORD") or getpass.getpass("Password: ")
if len(password) < 8:
    sys.exit("Password must be at least 8 characters.")

with psycopg2.connect(os.environ["DATABASE_URL"]) as conn, conn.cursor() as cur:
    cur.execute("SELECT group_id FROM user_groups WHERE group_name = 'Staff'")
    row = cur.fetchone()
    if row is None:
        cur.execute("INSERT INTO user_groups (group_name, description) "
                    "VALUES ('Staff', 'Can edit teams and assignments') RETURNING group_id")
        row = cur.fetchone()
    cur.execute("INSERT INTO users (group_id, username, password_hash) VALUES (%s, %s, %s)",
                (row[0], username, generate_password_hash(password)))
print(f"Staff user '{username}' created.")
