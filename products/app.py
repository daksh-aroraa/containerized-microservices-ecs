import os, uuid
from flask import Flask, jsonify, request
from common import table, init

app = Flask(__name__); init(app)
T = table(os.getenv("TABLE_NAME", "products"))

SEED = [("p1", "💻", "Laptop", 55000), ("p2", "📱", "Smartphone", 25000),
        ("p3", "🎧", "Headphones", 3000), ("p4", "⌚", "Smart Watch", 6000),
        ("p5", "📷", "Camera", 32000), ("p6", "⌨️", "Keyboard", 2000),
        ("p7", "🖱️", "Mouse", 800), ("p8", "🎒", "Backpack", 1500)]
if not T.scan(Limit=1)["Items"]:
    for i, em, n, pr in SEED:
        T.put_item(Item={"id": i, "emoji": em, "name": n, "price": pr})

@app.get("/products/health")
def health(): return jsonify(status="ok")

@app.get("/products")
def list_products(): return jsonify(T.scan()["Items"])

@app.get("/products/<pid>")
def get_product(pid):
    it = T.get_item(Key={"id": pid}).get("Item")
    return (jsonify(it), 200) if it else (jsonify(error="not found"), 404)

@app.post("/products")
def add_product():
    b = request.get_json(silent=True) or {}
    if not b.get("name") or not b.get("price"):
        return jsonify(error="name and price required"), 400
    it = {"id": uuid.uuid4().hex[:8], "emoji": b.get("emoji") or "📦",
          "name": b["name"], "price": int(b["price"])}
    T.put_item(Item=it)
    return jsonify(it), 201