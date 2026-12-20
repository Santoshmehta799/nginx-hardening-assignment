import os
from flask import Flask, jsonify

app = Flask(__name__)

@app.route("/")
def home():
    return jsonify({
        "service": "service-a",
        "status": "ok"
    })

@app.route("/health")
def health():
    return jsonify({
        "service": "service-a",
        "status": "healthy"
    })

if __name__ == "__main__":
    app.run(host=os.environ.get("BIND_HOST", "127.0.0.1"), port=8002)
