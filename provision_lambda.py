import os
import boto3
import time
from botocore.exceptions import ClientError

# --- ENV ---
DDB_TABLE = os.getenv("DYNAMODB_TABLE")
SENDER = os.getenv("SES_SENDER")
INSTANCE_PROFILE = os.getenv("INSTANCE_PROFILE")
SUBNET_ID = os.getenv("SUBNET_ID")
SECURITY_GROUP = os.getenv("SECURITY_GROUP")
AMI_ID = os.getenv("AMI_ID")
REGION = os.getenv("REGION", "eu-central-1")

# --- CLIENTS ---
ec2 = boto3.client("ec2", region_name=REGION)
dynamodb = boto3.resource("dynamodb", region_name=REGION)
ses = boto3.client("ses", region_name=REGION)
ssm = boto3.client("ssm", region_name=REGION)

table = dynamodb.Table(DDB_TABLE) if DDB_TABLE else None

# =========================----------
#  SOFTWARE COMMANDS 
# =========================----------
COMMON_COMMANDS = [
    "export DEBIAN_FRONTEND=noninteractive",
    "sudo apt-get update -y",
    "sudo apt-get -f install -y || true",
    "sudo snap install amazon-ssm-agent --classic || sudo apt-get install -y amazon-ssm-agent || true",
    "sudo systemctl enable amazon-ssm-agent || true",
    "sudo systemctl start amazon-ssm-agent || true",
    "sudo apt-get install -y snapd || true",
    "sudo systemctl enable snapd.socket || true",
    "sudo systemctl start snapd.socket || true",
    "timeout 5 bash -lc 'curl -s https://archive.ubuntu.com >/dev/null' || echo 'No internet for apt/snap' || true",
]

# =========================----------
#  USER DATA
# =========================----------
USERDATA = """#!/bin/bash
set -xe
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -y
sudo snap install amazon-ssm-agent --classic || sudo apt-get install -y amazon-ssm-agent || true
sudo systemctl enable amazon-ssm-agent || true
sudo systemctl start amazon-ssm-agent || true
sudo apt-get install -y snapd || true
sudo systemctl enable snapd.socket || true
sudo systemctl start snapd.socket || true
"""


# =========================----------
#   SSM ONLINE CHECK
# =========================----------
def wait_for_instance_managed(instance_id, timeout_seconds=900):
    start = time.time()
    while True:
        try:
            resp = ssm.describe_instance_information()
            infos = resp.get("InstanceInformationList", [])
            for info in infos:
                if info.get("InstanceId") == instance_id and info.get("PingStatus") == "Online":
                    return True
        except ClientError as e:
            print("SSM describe_instance_information error:", e)

        if time.time() - start > timeout_seconds:
            return False
        
        time.sleep(6)


# =========================----------
#   DYNAMODB UPDATE
# =========================----------
def ddb_update(emp_id, status, instance_id=None, ssm_err=None):
    if not table:
        print("[WARN] DDB table not set; skip update.")
        return
    try:
        update_expr = "SET #S = :s"
        expr_vals = {":s": status}
        expr_names = {"#S": "Status"}
        if instance_id:
            update_expr += ", instance_id = :iid"
            expr_vals[":iid"] = instance_id
        if ssm_err:
            update_expr += ", ssm_error = :serr"
            expr_vals[":serr"] = ssm_err[:1000]

        table.update_item(
            Key={"ID": emp_id},
            UpdateExpression=update_expr,
            ExpressionAttributeNames=expr_names,
            ExpressionAttributeValues=expr_vals,
        )
    except Exception as e:
        print("DynamoDB update error:", e)


# =========================----------
#   LAMBDA HANDLER
# =========================----------
def lambda_handler(event, context):
    detail = event.get("detail", {}) or {}
    action = str(detail.get("action", "")).lower()

    if action == "provision":
        return handle_provision(detail)
    elif action == "deprovision":
        return handle_deprovision(detail)
    else:
        return {"status": "ERROR", "message": f"Unknown or missing action: '{action}'"}


# =========================----------
#   PROVISION – ONLY COMMON APPS
# =========================----------
def handle_provision(detail):
    emp_id = detail.get("employee_id")
    department = str(detail.get("department", "IT"))
    email = detail.get("email")
    username = detail.get("username", emp_id)

    if not emp_id:
        return {"status": "ERROR", "message": "Missing employee_id"}

    # Launch instance
    try:
        resp = ec2.run_instances(
            ImageId=AMI_ID,
            MinCount=1,
            MaxCount=1,
            InstanceType="t3.micro",
            SubnetId=SUBNET_ID,
            SecurityGroupIds=[SECURITY_GROUP] if SECURITY_GROUP else [],
            IamInstanceProfile={"Name": INSTANCE_PROFILE} if INSTANCE_PROFILE else None,
            KeyName="EC2-Keypair",
            TagSpecifications=[{
                "ResourceType": "instance",
                "Tags": [
                    {"Key": "Name", "Value": f"vm-{emp_id}"},
                    {"Key": "EmployeeID", "Value": emp_id},
                    {"Key": "Department", "Value": department},
                    {"Key": "ProvisionedBy", "Value": "provision-lambda"},
                ]
            }],
            UserData=USERDATA
        )
        instance_id = resp["Instances"][0]["InstanceId"]
        print("Started instance:", instance_id)
        ec2.get_waiter("instance_running").wait(
            InstanceIds=[instance_id],
            WaiterConfig={"Delay": 5, "MaxAttempts": 60}
        )
    except ClientError as e:
        return {"status": "ERROR", "message": f"EC2 start error: {e}"}

    ddb_update(emp_id, "Starting", instance_id=instance_id)

    if not wait_for_instance_managed(instance_id, timeout_seconds=900):
        ddb_update(emp_id, "SSM not ready")
        return {"status": "ERROR", "message": "SSM agent not online", "instance_id": instance_id}

    # Run only COMMON commands
    final_status = None
    inv_details = {"Status": None, "StdOut": "", "StdErr": ""}

    try:
        send_resp = ssm.send_command(
            InstanceIds=[instance_id],
            DocumentName="AWS-RunShellScript",
            Parameters={"commands": COMMON_COMMANDS},
            TimeoutSeconds=3600
        )
        command_id = send_resp["Command"]["CommandId"]

        timeout = time.time() + 3600
        while time.time() < timeout:
            try:
                inv = ssm.get_command_invocation(
                    CommandId=command_id,
                    InstanceId=instance_id
                )
                status = inv.get("Status")
                if status in ("Success", "Failed", "Cancelled", "TimedOut"):
                    final_status = status
                    inv_details = {
                        "Status": status,
                        "StdOut": inv.get("StandardOutputContent", "")[:8000],
                        "StdErr": inv.get("StandardErrorContent", "")[:8000],
                    }
                    break
            except ClientError:
                pass

            time.sleep(6)

    except ClientError as e:
        print("SSM send_command error:", e)
        final_status = "Failed"

    if not final_status:
        final_status = "TimedOut"

    new_status = "Ready" if final_status == "Success" else f"Install error: {final_status}"

    ddb_update(emp_id, new_status, ssm_err=inv_details.get("StdErr", ""))

    # Try sending SES email
    if email:
        try:
            ses.send_email(
                Source=SENDER,
                Destination={"ToAddresses": [email]},
                Message={
                    "Subject": {"Data": f"VM klaar voor {username}"},
                    "Body": {"Text": {"Data": f"Beste {username},\n\nJe VM {instance_id} is aangemaakt en installatie staat op: {new_status}."}}
                }
            )
        except Exception as e:
            print("SES send error:", e)

    return {
        "status": "OK" if new_status == "Ready" else "ERROR",
        "instance_id": instance_id,
        "install_status": new_status,
        "ssm_output": inv_details
    }


# =========================----------
#   DEPROVISION
# =========================----------
def handle_deprovision(detail):
    emp_id = detail.get("employee_id")
    if not emp_id:
        return {"status": "ERROR", "message": "Missing employee_id"}

    try:
        resp = ec2.describe_instances(
            Filters=[
                {"Name": "tag:EmployeeID", "Values": [emp_id]},
                {"Name": "instance-state-name", "Values": ["running", "pending", "stopping", "stopped"]},
            ]
        )
        instances = [i["InstanceId"] for r in resp.get("Reservations", []) for i in r.get("Instances", [])]

        if instances:
            ec2.terminate_instances(InstanceIds=instances)
            ec2.get_waiter("instance_terminated").wait(
                InstanceIds=instances,
                WaiterConfig={"Delay": 3, "MaxAttempts": 40}
            )
        else:
            instances = []

    except Exception as e:
        return {"status": "ERROR", "message": f"EC2 terminate error: {e}"}

    try:
        if table:
            table.update_item(
                Key={"ID": emp_id},
                UpdateExpression="SET #S = :s REMOVE instance_id, ssm_error",
                ExpressionAttributeNames={"#S": "Status"},
                ExpressionAttributeValues={":s": "Deprovisioned"},
            )
    except Exception as e:
        print("DynamoDB update error:", e)

    return {"status": "OK", "terminated": instances}