import os
import requests
from flask import Flask, render_template, request, jsonify, redirect

app = Flask(__name__)
BACKEND_URL = os.getenv("BACKEND_URL", "http://hr-backend-svc:5001")

# -------------------
# Healthcheck
# -------------------
@app.route("/healthz")
def healthz():
    return "OK", 200

# -------------------
# Home / Employee list
# -------------------
@app.route("/")
def index():
    try:
        resp = requests.get(f"{BACKEND_URL}/api/employees", timeout=5)
        employees = resp.json().get("employees", []) if resp.status_code == 200 else []
    except Exception as e:
        employees = []
        print("Backend employees ophalen fout:", e)

    return render_template("index.html", employees=employees)

# -------------------
# New Employee
# -------------------
@app.route("/new", methods=["GET", "POST"])
def new_employee():
    if request.method == "POST":
        payload = {
            "first_name": request.form.get("first_name", ""),
            "last_name": request.form.get("last_name", ""),
            "email": request.form.get("email", ""),
            "department": request.form.get("department", "Default")
        }
        try:
            resp = requests.post(f"{BACKEND_URL}/create", json=payload, timeout=5)
            if resp.status_code == 200:
                return redirect("/")
            else:
                # Error wordt nu direct als JSON teruggegeven in de frontend (AJAX)
                return jsonify({"status": "ERROR", "message": resp.json().get("message", "Onbekende fout")}), 400
        except Exception as e:
            return jsonify({"status": "ERROR", "message": f"Fout bij maken medewerker: {e}"}), 500

    return render_template("new_employee.html")

# -------------------
# Provision Employee
# -------------------
@app.route("/provision/<emp_id>", methods=["POST"])
def provision(emp_id):
    try:
        resp = requests.post(f"{BACKEND_URL}/provision/{emp_id}", timeout=5)
        if resp.status_code == 200:
            return jsonify({"status": "OK"})
        else:
            return jsonify({"status": "ERROR", "message": resp.json().get("message", "Provision fout")})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Deprovision Employee
# -------------------
@app.route("/deprovision/<emp_id>", methods=["POST"])
def deprovision(emp_id):
    try:
        resp = requests.post(f"{BACKEND_URL}/deprovision/{emp_id}", timeout=5)
        if resp.status_code == 200:
            return jsonify({"status": "OK"})
        else:
            return jsonify({"status": "ERROR", "message": resp.json().get("message", "Deprovision fout")})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Delete Employee
# -------------------
@app.route("/delete/<emp_id>", methods=["POST"])
def delete(emp_id):
    try:
        resp = requests.post(f"{BACKEND_URL}/delete/{emp_id}", timeout=5)
        if resp.status_code == 200:
            return jsonify({"status": "OK"})
        else:
            return jsonify({"status": "ERROR", "message": resp.json().get("message", "Delete fout")})
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

# -------------------
# Generate enrollment code
# -------------------
@app.route("/generate_code/<emp_id>", methods=["POST"])
def generate_code(emp_id):
    try:
        resp = requests.post(f"{BACKEND_URL}/generate_code/{emp_id}", timeout=5)
        return jsonify(resp.json())
    except Exception as e:
        return jsonify({"status": "ERROR", "message": str(e)}), 500

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000, debug=True)