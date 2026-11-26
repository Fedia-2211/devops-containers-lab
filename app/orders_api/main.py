"""orders-api: the same service you debugged in the incident lab, now real.

Twelve-factor style:
  * all config comes from environment variables
  * logs go to stdout as JSON (one line per event)
  * no state on local disk; data lives in MariaDB
  * /healthz = liveness (is the process alive?)
  * /readyz  = readiness (can it serve traffic? i.e. is the DB reachable?)
"""
import json
import logging
import os
import sys
import time

from flask import Flask, g, jsonify, request

from . import db


class JsonFormatter(logging.Formatter):
    def format(self, record):
        entry = {
            "ts": time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(record.created)),
            "level": record.levelname,
            "msg": record.getMessage(),
        }
        for key in ("method", "path", "status", "ms"):
            if hasattr(record, key):
                entry[key] = getattr(record, key)
        return json.dumps(entry)


def _setup_logging():
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JsonFormatter())
    root = logging.getLogger()
    root.handlers = [handler]
    root.setLevel(os.environ.get("LOG_LEVEL", "INFO").upper())


def create_app():
    _setup_logging()
    log = logging.getLogger("orders-api")
    app = Flask(__name__)

    @app.before_request
    def _start_timer():
        g.start = time.monotonic()

    @app.after_request
    def _access_log(response):
        ms = round((time.monotonic() - g.start) * 1000, 1)
        if request.path not in ("/healthz",):  # keep probe noise out of logs
            log.info(
                "request",
                extra={"method": request.method, "path": request.path,
                       "status": response.status_code, "ms": ms},
            )
        return response

    @app.get("/healthz")
    def healthz():
        return jsonify(status="ok")

    @app.get("/readyz")
    def readyz():
        try:
            db.ping()
            return jsonify(status="ready")
        except Exception as exc:  # noqa: BLE001 - report any DB failure
            log.warning("readiness failed: %s", exc)
            return jsonify(status="not ready", error=str(exc)), 503

    @app.get("/version")
    def version():
        return jsonify(
            version=os.environ.get("APP_VERSION", "dev"),
            commit=os.environ.get("GIT_SHA", "unknown"),
            hostname=os.uname().nodename,
        )

    @app.get("/orders")
    def list_orders():
        return jsonify(orders=db.list_orders())

    @app.post("/orders")
    def create_order():
        body = request.get_json(silent=True) or {}
        item = str(body.get("item", "")).strip()
        if not item or len(item) > 64:
            return jsonify(error="'item' is required (max 64 chars)"), 400
        order_id = db.create_order(item)
        log.info("order created id=%s item=%s", order_id, item)
        return jsonify(id=order_id, item=item), 201

    log.info("orders-api starting version=%s", os.environ.get("APP_VERSION", "dev"))
    return app


app = create_app()
