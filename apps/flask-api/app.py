import os
import time

from flask import Flask, jsonify

app = Flask(__name__)
START_TIME = time.time()


@app.route("/")
def index():
    return jsonify({
        "service": "flask-api",
        "message": "Hello from a multi-stage, slim-image Flask container",
        "uptime_seconds": round(time.time() - START_TIME, 1),
    })


@app.route("/healthz")
def healthz():
    return jsonify({"status": "ok"})


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 5000)))
