data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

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
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  availability_zone      = aws_subnet.public.availability_zone
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.minecraft.id]
  iam_instance_profile   = aws_iam_instance_profile.minecraft.name
  key_name               = length(aws_key_pair.minecraft) > 0 ? aws_key_pair.minecraft[0].key_name : null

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
