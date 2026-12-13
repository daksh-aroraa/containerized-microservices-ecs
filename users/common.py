import os, boto3
from decimal import Decimal

def init(app):
    app.json.default = lambda o: int(o) if isinstance(o, Decimal) else str(o)
    if os.getenv("ENABLE_CORS"):          # sirf local ke liye
        from flask_cors import CORS
        CORS(app)

def table(name):
    ep = os.getenv("DYNAMODB_ENDPOINT")   # local DynamoDB ke liye; AWS par khaali rahega
    ddb = boto3.resource("dynamodb", region_name=os.getenv("AWS_REGION", "ap-south-1"), endpoint_url=ep)
    if ep:
        try:
            ddb.create_table(TableName=name, BillingMode="PAY_PER_REQUEST",
                KeySchema=[{"AttributeName": "id", "KeyType": "HASH"}],
                AttributeDefinitions=[{"AttributeName": "id", "AttributeType": "S"}])
        except ddb.meta.client.exceptions.ResourceInUseException:
            pass
    return ddb.Table(name)