import os, uuid
from flask import Flask, jsonify, request
from common import table, init

app = Flask(__name__); init(app)
T = table(os.getenv("TABLE_NAME", "users"))

@app.get("/users/health")
def health(): return jsonify(status="ok")

@app.get("/users")
def list_users(): return jsonify(T.scan()["Items"])

@app.get("/users/<uid>")
def get_user(uid):
    it = T.get_item(Key={"id": uid}).get("Item")
    return (jsonify(it), 200) if it else (jsonify(error="not found"), 404)

@app.post("/users")
def add_user():
    b = request.get_json(silent=True) or {}
    if not b.get("name") or not b.get("email"):
        return jsonify(error="name and email required"), 400
    it = {"id": uuid.uuid4().hex[:8], "name": b["name"], "email": b["email"]}
    T.put_item(Item=it)
    return jsonify(it), 201