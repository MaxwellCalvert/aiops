# Minecraft Java server on AWS

This Terraform configuration deploys a vanilla Minecraft Java server on a single EC2 instance. It creates a VPC, public subnet, security group, SSM-enabled EC2 instance, persistent EBS world volume, and static Elastic IP.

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

- The server is managed by systemd as `minecraft.service`.
- The world and server files are stored on the persistent EBS volume mounted at `/mnt/minecraft`.
- AWS SSM Session Manager is enabled. In the AWS console, open Systems Manager > Session Manager and start a session for the instance ID from the Terraform output.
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

The first boot downloads the requested server jar and initializes the world. It can take several minutes.

## Cost and lifecycle

The default `t3.small`, 20 GB gp3 world volume, and Elastic IP are intended for a small server. AWS charges for compute, storage, and Elastic IP usage. Destroying the Terraform stack removes the EC2 instance but preserves the world EBS volume because it has `prevent_destroy`. You must remove that lifecycle protection and explicitly destroy the volume when you want to delete the world.

The server is not backed up automatically. For a production world, create periodic EBS snapshots.

## Updating

Change `minecraft_version` and run `terraform apply`. Terraform replaces the EC2 instance, then reattaches the existing world volume and downloads the new server jar. Existing `server.properties`, `whitelist.json`, and world data remain on the volume.
