from flask import Flask, request, jsonify
import boto3
import os
import json
import random
import string

app = Flask(__name__)

AWS_REGION = os.getenv("AWS_REGION", "eu-central-1")
EVENT_BUS = os.getenv("EVENT_BUS", "hr-event-bus")
TABLE_NAME = os.getenv("DDB_TABLE", "EmployeeTable")

dynamodb = boto3.resource("dynamodb", region_name=AWS_REGION)
TABLE = dynamodb.Table(TABLE_NAME)
events_client = boto3.client("events", region_name=AWS_REGION)

# -------------------
# Healthcheck
# -------------------
@app.route("/healthz")
def healthz():
    return jsonify({"status": "OK"}), 200

# -------------------
# Employee List
# -------------------
@app.route("/", methods=["GET"])
@app.route("/employees", methods=["GET"])
def list_employees():
    try:
        items = TABLE.scan().get("Items", [])
        for i in items:
            i.setdefault("ID", "")
            i.setdefault("first_name", "")
            i.setdefault("last_name", "")
            i.setdefault("email", "")
            i.setdefault("Department", "")
            i.setdefault("Status", "Geen VM")
        return jsonify({"employees": items})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Employee List
# -------------------
@app.route("/api/employees", methods=["GET"])
def api_employees():
    try:
        items = TABLE.scan().get("Items", [])
        for i in items:
            i.setdefault("ID", "")
            i.setdefault("first_name", "")
            i.setdefault("last_name", "")
            i.setdefault("email", "")
            i.setdefault("Department", "")
            i.setdefault("Status", "Geen VM")
        return jsonify({"employees": items})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Create Employee
# -------------------
@app.route("/create", methods=["POST"])
def create_employee():
    allowed_departments = ["IT", "Development", "HR", "Sales", "Support"]

    detail = request.get_json() or {}

    department = detail.get("department") or detail.get("Department") or "Default"
    if department not in allowed_departments:
        return jsonify({"status": "ERROR", "message": f"Ongeldige afdeling: {department}"}), 400

    try:
        items = TABLE.scan().get("Items", [])
        existing_ids = [i.get("ID", "") for i in items if i.get("ID", "").startswith("EMP")]
        if existing_ids:
            max_num = max([int(e[3:]) for e in existing_ids])
            emp_id = f"EMP{max_num + 1:03d}"
        else:
            emp_id = "EMP001"
    except Exception as e:
        return jsonify({"status": "ERROR", "message": f"Fout bij ID genereren: {e}"}), 500

    try:
        TABLE.put_item(Item={
            "ID": emp_id,
            "first_name": detail.get("first_name", ""),
            "last_name": detail.get("last_name", ""),
            "email": detail.get("email", ""),
            "Department": department,
            "Status": "Geen VM"
        })

        events_client.put_events(
            Entries=[{
                "Source": "hr.backend",
                "DetailType": "employee.created",
                "Detail": json.dumps({
                    "action": "provision",
                    "employee_id": emp_id,
                    "department": department,
                    "email": detail.get("email")
                }),
                "EventBusName": EVENT_BUS
            }]
        )
        return jsonify({"status": "OK", "employee_id": emp_id})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Delete Employee
# -------------------
@app.route("/delete/<emp_id>", methods=["POST"])
def delete_employee(emp_id):
    try:
        TABLE.delete_item(Key={"ID": emp_id})
        events_client.put_events(
            Entries=[{
                "Source": "hr.backend",
                "DetailType": "employee.deleted",
                "Detail": json.dumps({"employee_id": emp_id}),
                "EventBusName": EVENT_BUS
            }]
        )
        return jsonify({"status": "OK"})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Provision Employee
# -------------------
@app.route("/provision/<emp_id>", methods=["POST"])
def provision_employee(emp_id):
    try:
        emp_item = TABLE.get_item(Key={"ID": emp_id}).get("Item")
        if not emp_item:
            return jsonify({"status": "ERROR", "message": f"Medewerker {emp_id} niet gevonden"}), 404
        
        TABLE.update_item(
            Key={"ID": emp_id},
            UpdateExpression="SET #S = :s",
            ExpressionAttributeNames={"#S": "Status"},
            ExpressionAttributeValues={":s": "Provisioning"}
        )

        events_client.put_events(
            Entries=[{
                "Source": "hr.backend",
                "DetailType": "vm.provision",
                "Detail": json.dumps({
                    "action": "provision",
                    "employee_id": emp_id,
                    "department": emp_item.get("Department"),
                    "email": emp_item.get("email")
                }),
                "EventBusName": EVENT_BUS
            }]
        )
        return jsonify({"status": "OK", "message": f"Provision event voor {emp_id} gestuurd"})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Deprovision Employee
# -------------------
@app.route("/deprovision/<emp_id>", methods=["POST"])
def deprovision_employee(emp_id):
    try:
        TABLE.update_item(
            Key={"ID": emp_id},
            UpdateExpression="SET #S = :s",
            ExpressionAttributeNames={"#S": "Status"},
            ExpressionAttributeValues={":s": "Deprovisioning"}
        )
        events_client.put_events(
            Entries=[{
                "Source": "hr.backend",
                "DetailType": "vm.deprovision",
                "Detail": json.dumps({
                    "action": "deprovision",
                    "employee_id": emp_id
                }),
                "EventBusName": EVENT_BUS
            }]
        )
        return jsonify({"status": "OK", "message": f"Deprovision event voor {emp_id} gestuurd"})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Generate enrollment code
# -------------------
@app.route("/generate_code/<emp_id>", methods=["POST"])
def generate_code(emp_id):
    code = "".join(random.choices(string.ascii_uppercase + string.digits, k=8))
    try:
        TABLE.update_item(
            Key={"ID": emp_id},
            UpdateExpression="SET enrollment_code = :c",
            ExpressionAttributeValues={":c": code}
        )
        return jsonify({"status": "OK", "code": code})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5001, debug=True)