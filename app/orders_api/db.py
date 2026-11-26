"""Tiny data layer. One short-lived connection per call keeps it simple."""
import os

import pymysql


def _connect():
    return pymysql.connect(
        host=os.environ.get("DB_HOST", "localhost"),
        port=int(os.environ.get("DB_PORT", "3306")),
        user=os.environ.get("DB_USER", "app"),
        password=os.environ.get("DB_PASSWORD", ""),
        database=os.environ.get("DB_NAME", "appdb"),
        connect_timeout=10,
        cursorclass=pymysql.cursors.DictCursor,
    )


def ping():
    conn = _connect()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT 1")
    finally:
        conn.close()


def list_orders():
    conn = _connect()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT id, item FROM orders ORDER BY id")
            return cur.fetchall()
    finally:
        conn.close()


def create_order(item):
    conn = _connect()
    try:
        with conn.cursor() as cur:
            cur.execute("INSERT INTO orders (item) VALUES (%s)", (item,))
            conn.commit()
            return cur.lastrowid
    finally:
        conn.close()
