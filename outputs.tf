output "minecraft_address" {
  description = "Address to enter in the Minecraft Java Edition multiplayer menu."
  value       = "${aws_eip.minecraft.public_ip}:${var.minecraft_port}"
}

output "minecraft_ip" {
  description = "Static public IPv4 address of the server."
  value       = aws_eip.minecraft.public_ip
}

output "instance_id" {
  description = "EC2 instance ID. Use it for AWS SSM Session Manager."
  value       = aws_instance.minecraft.id
}

output "world_volume_id" {
  description = "Persistent EBS volume ID for the Minecraft world."
  value       = aws_ebs_volume.world.id
}

output "world_snapshot_policy_arn" {
  description = "ARN of the daily world snapshot lifecycle policy, when enabled."
  value       = var.enable_world_backups ? aws_dlm_lifecycle_policy.world[0].arn : null
}

output "mcp_api_key" {
  description = "API key used to connect the MCP server to the SMC plugin."
  value       = aws_ssm_parameter.mcp_api_key.value
  sensitive   = true
}
