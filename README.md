# Minecraft Java server on AWS

This Terraform configuration deploys a Paper Minecraft Java server on a single EC2 instance. It creates a VPC, public subnet, security group, SSM-enabled EC2 instance, persistent EBS world volume, and static Elastic IP.

It also installs the SMC plugin and exposes its HTTP API only on the EC2
instance's localhost interface. The local MCP server connects through an SSM
port-forwarding tunnel.

## Requirements

- Terraform 1.5 or newer
- An AWS account and credentials with permission to create the resources
- A Minecraft Java Edition username for each friend

## Deploy

```bash
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and add your friends' Java usernames.
terraform init
terraform plan
terraform apply
```

After `apply`, use the `minecraft_address` output in Minecraft's multiplayer menu.

## MCP server and monitoring

The SMC plugin is installed in `/mnt/minecraft/plugins`. Its configuration is
stored in `/mnt/minecraft/plugins/SMC/config.yml`, and its API key is stored
as a SecureString parameter and is available from Terraform:

```bash
terraform output -raw mcp_api_key
```

Install AWS CLI v2 and the Session Manager plugin on the local machine.
Then start the SSM tunnel:

```bash
chmod +x scripts/start-minecraft-mcp-tunnel.sh
scripts/start-minecraft-mcp-tunnel.sh
```

Keep that terminal open. The project [MCP configuration](.vscode/mcp.json)
starts `minecraft-server-mcp` from a dedicated Python 3.12 virtual environment.
The MCP SDK is pinned to `mcp==1.25.0` because it retains the package's
`list_tools` and `call_tool` decorators while supporting the current MCP
protocol version.
call the `connect` tool with:

```json
{
  "url": "http://127.0.0.1:8080",
  "api_key": "THE_VALUE_FROM_TERRAFORM_OUTPUT",
  "timeout": 10
}
```

The package's `status` tool reports basic server status. For TPS and MSPT,
call `send_command` with `tps` and `mspt`:

```json
{
  "api_key": "THE_VALUE_FROM_TERRAFORM_OUTPUT",
  "commands": ["tps", "mspt"]
}
```

To change the server's simulation distance, call `set_simulation_distance`
with an integer from 1 through 32:

```json
{
  "api_key": "THE_VALUE_FROM_TERRAFORM_OUTPUT",
  "distance": 12
}
```

The tool updates the live server and persists `simulation-distance` in
`server.properties`.

The SMC plugin API is bound to `127.0.0.1`, so it is not exposed through the
AWS security group. The SSM tunnel is the only supported local connection path.

### Lag response

When reviewing `get_logs` output, check the TPS and MSPT messages:

- A TPS value below 15 indicates lag.
- An MSPT average, minimum, or maximum above 50 indicates lag.

If either threshold is crossed, provide one immediate, low-downtime mitigation
and one infrastructure change that may prevent the issue in future. For an
immediate mitigation, request permission to call `set_simulation_distance`
with a suggested distance of 5. The tool changes the live server without a
restart and persists the setting. If permission is denied or unavailable,
leave the server unchanged.

For future prevention, suggest changing `instance_type` in `terraform.tfvars`
from the default burstable `t3.medium` to a compute-optimized instance such as
`c6i.large`, followed by `terraform plan` and `terraform apply`. This is a
potential CPU-capacity improvement, not a guarantee that every lag source will
be removed.

## Administration

- The server is managed by systemd as `minecraft.service` and runs the latest Paper build for `minecraft_version`.
- The world and server files are stored on the persistent EBS volume mounted at `/mnt/minecraft`.
- Daily EBS snapshots retain the last seven world versions by default.
- EC2 system-check failures trigger automatic recovery, while instance-check failures trigger a reboot.
- AWS SSM Session Manager is enabled. In the AWS console, open Systems Manager > Session Manager and start a session for the instance ID from the Terraform output.
- The boot script explicitly installs and starts the Amazon SSM Agent.
- Direct SSH is disabled by default. To enable it, set `admin_cidrs` and `ssh_public_key`.
- The server starts automatically and restarts after failures.

Useful commands inside an SSM session:

```bash
sudo systemctl status minecraft
sudo journalctl -u minecraft -f
sudo systemctl restart minecraft
```

If a previous boot timed out while waiting for the world volume, inspect the
boot log:

```bash
sudo cat /var/log/cloud-init-output.log
sudo cloud-init status --long
```

Run `terraform apply` to replace the instance with the repaired user-data
script. The existing world volume is preserved and reattached. The repaired
script creates the systemd unit before waiting for the EBS volume, so a timeout
reports a visible failed/inactive unit instead of
`Unit minecraft.service could not be found`.

If `systemctl status minecraft` reports `Loaded: masked`, the unit is explicitly
blocked by a symlink to `/dev/null`. Waiting for the server to start will not
resolve it. Run `terraform apply` to replace the instance with the repaired
boot script, which removes the mask symlink before recreating the unit.

The first boot downloads the latest Paper build for the requested Minecraft version and initializes the world. It can take several minutes.

## Reliability

The configuration uses a persistent EBS world volume, automatic daily DLM snapshots, EC2 status-check alarms, and API termination protection. The snapshot policy retains seven daily snapshots and is configurable with `snapshot_retention_count`.

The system-status alarm recovers the instance on a healthy host, preserving the instance ID and attached EBS volume. The instance-status alarm reboots the instance when the guest operating system or network status check fails.

Set `enable_termination_protection = false` before running `terraform destroy`; otherwise AWS prevents EC2 deletion.

## Cost and lifecycle

The default `t3.medium`, 20 GB gp3 world volume, and Elastic IP are intended for a small server. The `t3.medium` instance has 4 GiB of memory and a higher CPU baseline than `t3.small`, reducing the risk of server stalls under load. AWS charges for compute, storage, snapshots, and Elastic IP usage. Destroying the Terraform stack removes the EC2 instance but preserves the world EBS volume because it has `prevent_destroy`. You must remove that lifecycle protection and explicitly destroy the volume when you want to delete the world.

For a server that is only needed at certain times, set `enable_scheduled_shutdown = true`. EventBridge Scheduler then starts and stops the EC2 instance using `server_start_schedule`, `server_stop_schedule`, and `schedule_timezone`. The default schedule is Friday-Sunday evenings through early Monday morning in the America/Chicago time zone. Scheduled shutdowns stop EC2 compute billing while retaining the EBS volume and Elastic IP.

The server has automatic daily EBS snapshots by default. Snapshot retention is configurable, and snapshots remain billed separately from the live world volume.

## Updating

Change `minecraft_version` and run `terraform apply`. Terraform replaces the EC2 instance, then reattaches the existing world volume and downloads the latest Paper build for that version. Existing `server.properties`, `whitelist.json`, and world data remain on the volume.
