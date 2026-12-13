
import os
import uuid
import time
import requests

from boto3.dynamodb.conditions import Attr
from flask import Flask, jsonify, request
from common import table, init

app = Flask(__name__)
init(app)

T = table(os.getenv("TABLE_NAME", "orders"))
USERS = os.getenv("USERS_URL", "http://users:5000")
PRODUCTS = os.getenv("PRODUCTS_URL", "http://products:5000")


@app.get("/orders/health")
def health():
    return jsonify(status="ok")


@app.get("/orders")
def list_orders():
    uid = request.args.get("user_id")

    items = (
        T.scan(FilterExpression=Attr("user_id").eq(uid))["Items"]
        if uid
        else T.scan()["Items"]
    )

    return jsonify(
        sorted(items, key=lambda o: o["created"], reverse=True)
    )


@app.post("/orders")
def create_order():
    b = request.get_json(silent=True) or {}

    try:
        u = requests.get(
            f"{USERS}/users/{b.get('user_id')}",
            timeout=3
        )

        p = requests.get(
            f"{PRODUCTS}/products/{b.get('product_id')}",
            timeout=3
        )

    except requests.RequestException:
        app.logger.exception("Dependency request failed")
        return jsonify(error="dependency unavailable"), 503

    if u.status_code != 200 or p.status_code != 200:
        return jsonify(error="invalid user or product"), 400

    qty = max(1, int(b.get("qty", 1)))

    order = {
        "id": uuid.uuid4().hex[:8],
        "user_id": b["user_id"],
        "user": u.json()["name"],
        "product": p.json()["name"],
        "qty": qty,
        "total": p.json()["price"] * qty,
        "created": int(time.time())
    }

    T.put_item(Item=order)

    return jsonify(order), 201
