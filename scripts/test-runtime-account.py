"""Exercise runtime's real AWS provider after terraform init in runtime."""

from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import os
import shutil
import subprocess
from tempfile import TemporaryDirectory
from threading import Thread


EXPECTED_ACCOUNT = "123456789012"
OTHER_ACCOUNT = "210987654321"
RUNTIME = Path(__file__).resolve().parents[1] / "runtime"


class LocalAWS(BaseHTTPRequestHandler):
    def do_POST(self):
        request = self.rfile.read(int(self.headers["Content-Length"]))
        if request.startswith(b"Action=GetCallerIdentity"):
            self.server.calls.append("STS")
            account = self.server.account
            content_type = "text/xml"
            response = f"""
<GetCallerIdentityResponse xmlns="https://sts.amazonaws.com/doc/2011-06-15/">
  <GetCallerIdentityResult>
    <Arn>arn:aws:iam::{account}:user/test-fixture</Arn>
    <UserId>test-fixture</UserId>
    <Account>{account}</Account>
  </GetCallerIdentityResult>
</GetCallerIdentityResponse>""".strip()
        elif self.headers.get("X-Amz-Target") == "AmazonSSM.GetParameter":
            self.server.calls.append("SSM")
            content_type = "application/x-amz-json-1.1"
            response = '{"Parameter":{"Name":"/runtime-test","Type":"String","Value":"fixture","Version":1}}'
        else:
            self.server.calls.append("unexpected")
            self.send_error(400)
            return

        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.end_headers()
        self.wfile.write(response.encode())

    def log_message(self, *_args):
        pass


terraform = shutil.which("terraform")
if terraform is None:
    raise SystemExit("terraform must be on PATH")

with TemporaryDirectory() as tmp, HTTPServer(("127.0.0.1", 0), LocalAWS) as server:
    root = Path(tmp)
    for name in ("providers.tf", "variables.tf", ".terraform.lock.hcl"):
        shutil.copyfile(RUNTIME / name, root / name)
    # Use the same provider requirements with a local backend and only one data read.
    versions = (RUNTIME / "versions.tf").read_text()
    (root / "versions.tf").write_text(versions.replace('  backend "s3" {}\n', ""))
    (root / "probe.tf").write_text('data "aws_ssm_parameter" "probe" { name = "/runtime-test" }\n')

    endpoint = f"http://127.0.0.1:{server.server_port}"
    env = {
        "PATH": os.defpath,
        "HOME": tmp,
        "CHECKPOINT_DISABLE": "1",
        "AWS_ACCESS_KEY_ID": "test-fixture",
        "AWS_SECRET_ACCESS_KEY": "test-fixture",
        "AWS_CONFIG_FILE": "/dev/null",
        "AWS_SHARED_CREDENTIALS_FILE": "/dev/null",
        "AWS_EC2_METADATA_DISABLED": "true",
        "AWS_ENDPOINT_URL": endpoint,
        "AWS_MAX_ATTEMPTS": "1",
        "HTTP_PROXY": endpoint,
        "HTTPS_PROXY": endpoint,
        "NO_PROXY": "127.0.0.1",
    }
    plugins = RUNTIME / ".terraform" / "providers"
    subprocess.run(
        [terraform, "init", "-input=false", "-lockfile=readonly", "-no-color", f"-plugin-dir={plugins}"],
        cwd=root, env=env, timeout=60, check=True,
    )
    thread = Thread(target=server.serve_forever)
    thread.start()
    try:
        for account, exit_code, expected_calls in (
            (EXPECTED_ACCOUNT, 0, {"STS", "SSM"}),
            (OTHER_ACCOUNT, 1, {"STS"}),
        ):
            server.account = account
            server.calls = []
            result = subprocess.run(
                [terraform, "plan", "-input=false", "-no-color", f"-var=hml_account_id={EXPECTED_ACCOUNT}"],
                cwd=root, env=env, timeout=35, capture_output=True, text=True,
            )
            print(f"STS account {account}: plan exit={result.returncode}, requests={server.calls}", flush=True)
            if (
                result.returncode != exit_code
                or set(server.calls) != expected_calls
                or (exit_code == 1 and f"AWS account ID not allowed: {account}" not in result.stderr)
            ):
                raise SystemExit(f"Unexpected runtime account check result.\n{result.stdout}{result.stderr}")
    finally:
        server.shutdown()
        thread.join()
