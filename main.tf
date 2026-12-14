data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_partition" "current" {}

resource "aws_vpc" "minecraft" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "minecraft-vpc"
  }
}

resource "aws_internet_gateway" "minecraft" {
  vpc_id = aws_vpc.minecraft.id

  tags = {
    Name = "minecraft-igw"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.minecraft.id
  cidr_block              = "10.20.1.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = {
    Name = "minecraft-public-subnet"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.minecraft.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.minecraft.id
  }

  tags = {
    Name = "minecraft-public-route-table"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "minecraft" {
  name        = "minecraft-server"
  description = "Minecraft server and optional SSH access"
  vpc_id      = aws_vpc.minecraft.id

  dynamic "ingress" {
    for_each = var.minecraft_ingress_cidrs

    content {
      description = "Minecraft Java server"
      from_port   = var.minecraft_port
      to_port     = var.minecraft_port
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = var.admin_cidrs

    content {
      description = "SSH administration"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  egress {
    description = "Allow outbound updates and server connections"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "minecraft-security-group"
  }
}

resource "aws_iam_role" "minecraft" {
  name = "minecraft-ec2-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })

  tags = {
    Name = "minecraft-ec2-ssm-role"
  }
}

resource "aws_iam_role_policy_attachment" "minecraft_ssm" {
  role       = aws_iam_role.minecraft.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "random_password" "mcp_api_key" {
  length           = 48
  special          = true
  override_special = "_-"
}

resource "aws_ssm_parameter" "mcp_api_key" {
  name        = "/minecraft-server/mcp-api-key"
  description = "API key for the localhost-only SMC plugin HTTP API"
  type        = "SecureString"
  value       = coalesce(var.mcp_api_key, random_password.mcp_api_key.result)

  tags = {
    Name = "minecraft-mcp-api-key"
  }
}

resource "aws_iam_role_policy" "mcp_parameter" {
  name = "minecraft-mcp-parameter-read"
  role = aws_iam_role.minecraft.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ssm:GetParameter"]
      Resource = aws_ssm_parameter.mcp_api_key.arn
    }]
  })
}

resource "aws_iam_instance_profile" "minecraft" {
  name = "minecraft-ec2-ssm-profile"
  role = aws_iam_role.minecraft.name
}

resource "aws_key_pair" "minecraft" {
  count = var.ssh_public_key != "" ? 1 : 0

  key_name   = "minecraft-server-key"
  public_key = var.ssh_public_key
}

resource "aws_instance" "minecraft" {
  ami                                  = data.aws_ssm_parameter.al2023.value
  instance_type                        = var.instance_type
  availability_zone                    = aws_subnet.public.availability_zone
  subnet_id                            = aws_subnet.public.id
  vpc_security_group_ids               = [aws_security_group.minecraft.id]
  iam_instance_profile                 = aws_iam_instance_profile.minecraft.name
  key_name                             = length(aws_key_pair.minecraft) > 0 ? aws_key_pair.minecraft[0].key_name : null
  disable_api_termination              = var.enable_termination_protection
  instance_initiated_shutdown_behavior = "stop"

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    minecraft_version   = var.minecraft_version
    minecraft_port      = var.minecraft_port
    minecraft_memory_mb = var.minecraft_memory_mb
    whitelist_enabled   = var.whitelist_enabled
    whitelist_usernames = jsonencode(var.whitelist_usernames)
    motd                = var.motd
    gamemode            = var.gamemode
    difficulty          = var.difficulty
    max_players         = var.max_players
    pvp                 = var.pvp
    online_mode         = var.online_mode
    aws_region          = var.aws_region
    mcp_api_key_name    = aws_ssm_parameter.mcp_api_key.name
    mcp_http_port       = var.mcp_http_port
    mcp_plugin_ref      = var.mcp_plugin_ref
  })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  tags = {
    Name = "minecraft-server"
  }
}

resource "aws_ebs_volume" "world" {
  availability_zone = aws_subnet.public.availability_zone
  size              = var.world_volume_size_gb
  type              = "gp3"
  encrypted         = true

  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name = "minecraft-world"
  }
}

resource "aws_volume_attachment" "world" {
  device_name  = "/dev/sdf"
  volume_id    = aws_ebs_volume.world.id
  instance_id  = aws_instance.minecraft.id
  force_detach = false
}

resource "aws_iam_role" "dlm" {
  name = "minecraft-dlm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "dlm.amazonaws.com"
      }
    }]
  })

  tags = {
    Name = "minecraft-dlm-role"
  }
}

resource "aws_iam_role_policy_attachment" "dlm" {
  role       = aws_iam_role.dlm.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSDataLifecycleManagerServiceRole"
}

resource "aws_dlm_lifecycle_policy" "world" {
  count = var.enable_world_backups ? 1 : 0

  description        = "Daily Minecraft world snapshots"
  execution_role_arn = aws_iam_role.dlm.arn
  state              = "ENABLED"

  policy_details {
    resource_types = ["VOLUME"]
    target_tags = {
      Name = "minecraft-world"
    }

    schedule {
      name = "daily-minecraft-world"

      create_rule {
        interval      = 24
        interval_unit = "HOURS"
        times         = ["04:00"]
      }

      retain_rule {
        count = var.snapshot_retention_count
      }

      tags_to_add = {
        SnapshotCreator = "DLM"
      }

      copy_tags = true
    }
  }

  tags = {
    Name = "minecraft-world-backups"
  }
}

resource "aws_cloudwatch_metric_alarm" "system_check" {
  alarm_name          = "minecraft-system-status-check"
  alarm_description   = "Recover the Minecraft instance when the EC2 system status check fails."
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "StatusCheckFailed_System"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  actions_enabled     = true
  alarm_actions       = ["arn:${data.aws_partition.current.partition}:automate:${var.aws_region}:ec2:recover"]
  treat_missing_data  = "missing"

  dimensions = {
    InstanceId = aws_instance.minecraft.id
  }
}

resource "aws_cloudwatch_metric_alarm" "instance_check" {
  alarm_name          = "minecraft-instance-status-check"
  alarm_description   = "Reboot the Minecraft instance when the EC2 instance status check fails."
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "StatusCheckFailed_Instance"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  actions_enabled     = true
  alarm_actions       = ["arn:${data.aws_partition.current.partition}:automate:${var.aws_region}:ec2:reboot"]
  treat_missing_data  = "missing"

  dimensions = {
    InstanceId = aws_instance.minecraft.id
  }
}

resource "aws_iam_role" "scheduler" {
  count = var.enable_scheduled_shutdown ? 1 : 0
  name  = "minecraft-scheduler-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "scheduler.amazonaws.com"
      }
    }]
  })

  tags = {
    Name = "minecraft-scheduler-role"
  }
}

resource "aws_iam_role_policy" "scheduler" {
  count = var.enable_scheduled_shutdown ? 1 : 0
  name  = "minecraft-scheduler-policy"
  role  = aws_iam_role.scheduler[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ec2:StartInstances", "ec2:StopInstances"]
      Resource = aws_instance.minecraft.arn
    }]
  })
}

resource "aws_scheduler_schedule" "start" {
  count = var.enable_scheduled_shutdown ? 1 : 0

  name                         = "minecraft-start"
  description                  = "Start the Minecraft EC2 instance"
  schedule_expression          = var.server_start_schedule
  schedule_expression_timezone = var.schedule_timezone
  state                        = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:${data.aws_partition.current.partition}:scheduler:::aws-sdk:ec2:startInstances"
    role_arn = aws_iam_role.scheduler[0].arn
    input    = jsonencode({ InstanceIds = [aws_instance.minecraft.id] })
  }

  depends_on = [aws_iam_role_policy.scheduler]
}

resource "aws_scheduler_schedule" "stop" {
  count = var.enable_scheduled_shutdown ? 1 : 0

  name                         = "minecraft-stop"
  description                  = "Stop the Minecraft EC2 instance"
  schedule_expression          = var.server_stop_schedule
  schedule_expression_timezone = var.schedule_timezone
  state                        = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:${data.aws_partition.current.partition}:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = aws_iam_role.scheduler[0].arn
    input    = jsonencode({ InstanceIds = [aws_instance.minecraft.id] })
  }

  depends_on = [aws_iam_role_policy.scheduler]
}

resource "aws_eip" "minecraft" {
  domain = "vpc"

  tags = {
    Name = "minecraft-server-eip"
  }
}

resource "aws_eip_association" "minecraft" {
  allocation_id = aws_eip.minecraft.id
  instance_id   = aws_instance.minecraft.id
}
