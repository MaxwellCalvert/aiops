# Minecraft Java server on AWS

This Terraform configuration deploys a Paper Minecraft Java server on a single EC2 instance. It creates a VPC, public subnet, security group, SSM-enabled EC2 instance, persistent EBS world volume, and static Elastic IP.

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
