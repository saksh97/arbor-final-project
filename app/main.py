import os
import socket

from flask import Flask, Response, jsonify, render_template
from prometheus_client import CONTENT_TYPE_LATEST, Counter, generate_latest

from ui_config import UI

app = Flask(__name__)

REQUESTS = Counter(
    "webapp_http_requests_total",
    "Total HTTP requests handled by the demo app",
    ["endpoint"],
)


def runtime_info() -> dict:
    """Facts that change per deployment / per pod."""
    return {
        "version": os.getenv("APP_VERSION", "dev"),
        "pod": os.getenv("POD_NAME", socket.gethostname()),
    }

@app.route("/")
def index():
    REQUESTS.labels(endpoint="/").inc()
    return render_template("index.html", ui=UI, info=runtime_info())


@app.route("/api/info")
def api_info():
    REQUESTS.labels(endpoint="/api/info").inc()
    return jsonify({**runtime_info(), "headline": UI["headline"]})


@app.route("/healthz")
def healthz():
    return jsonify(status="ok")


@app.route("/metrics")
def metrics():
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)



if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000)
