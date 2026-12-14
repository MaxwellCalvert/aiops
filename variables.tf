variable "aws_region" {
  description = "AWS region in which to deploy the server."
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type. t3.medium provides enough memory and CPU headroom for a few friends."
  type        = string
  default     = "t3.medium"
}

variable "minecraft_version" {
  description = "Minecraft Java Edition version for which to download the latest Paper build."
  type        = string
  default     = "26.4"

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+$", var.minecraft_version))
    error_message = "minecraft_version may contain only letters, numbers, dots, underscores, and hyphens."
  }
}

variable "minecraft_port" {
  description = "TCP port used by the Minecraft server."
  type        = number
  default     = 25565

  validation {
    condition     = var.minecraft_port >= 1 && var.minecraft_port <= 65535
    error_message = "minecraft_port must be between 1 and 65535."
  }
}

variable "minecraft_memory_mb" {
  description = "Java heap size in MB. Leave enough RAM for the operating system."
  type        = number
  default     = 2048

  validation {
    condition     = var.minecraft_memory_mb >= 768 && var.minecraft_memory_mb <= 8192
    error_message = "minecraft_memory_mb must be between 768 and 8192."
  }
}

variable "mcp_api_key" {
  description = "Optional API key for the SMC plugin. A random key is generated when omitted."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = var.mcp_api_key == null || length(var.mcp_api_key) >= 32
    error_message = "mcp_api_key must be at least 32 characters when provided."
  }
}

variable "mcp_http_port" {
  description = "Localhost-only port used by the SMC plugin HTTP API."
  type        = number
  default     = 8080

  validation {
    condition     = var.mcp_http_port >= 1 && var.mcp_http_port <= 65535
    error_message = "mcp_http_port must be between 1 and 65535."
  }
}

variable "mcp_plugin_ref" {
  description = "Git commit used to build the SMC plugin."
  type        = string
  default     = "44d008cfe611c8d3944a756dbd872c0c8da66d9a"

  validation {
    condition     = can(regex("^[0-9a-f]{40}$", var.mcp_plugin_ref))
    error_message = "mcp_plugin_ref must be a full 40-character Git commit SHA."
  }
}

variable "minecraft_ingress_cidrs" {
  description = "IPv4 CIDRs allowed to connect to the Minecraft port."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "admin_cidrs" {
  description = "IPv4 CIDRs allowed to use SSH. Empty disables SSH ingress."
  type        = list(string)
  default     = []
}

variable "ssh_public_key" {
  description = "Optional SSH public key for direct EC2 access. Leave empty to use AWS SSM."
  type        = string
  default     = ""
  sensitive   = true
}

variable "world_volume_size_gb" {
  description = "Persistent EBS volume size for the Minecraft world."
  type        = number
  default     = 20

  validation {
    condition     = var.world_volume_size_gb >= 8 && var.world_volume_size_gb <= 1024
    error_message = "world_volume_size_gb must be between 8 and 1024."
  }
}

variable "enable_world_backups" {
  description = "Create automatic daily snapshots of the persistent world volume."
  type        = bool
  default     = true
}

variable "snapshot_retention_count" {
  description = "Number of daily world snapshots to retain."
  type        = number
  default     = 7

  validation {
    condition     = var.snapshot_retention_count >= 1 && var.snapshot_retention_count <= 365
    error_message = "snapshot_retention_count must be between 1 and 365."
  }
}

variable "enable_termination_protection" {
  description = "Prevent accidental EC2 API termination. Set false before destroying the stack."
  type        = bool
  default     = true
}

variable "enable_scheduled_shutdown" {
  description = "Automatically start and stop the server on a schedule to reduce idle compute cost."
  type        = bool
  default     = false
}

variable "server_start_schedule" {
  description = "EventBridge Scheduler expression for starting the server."
  type        = string
  default     = "cron(0 18 ? * FRI,SAT,SUN *)"

  validation {
    condition     = can(regex("^(cron\\(.+\\)|rate\\(.+\\))$", var.server_start_schedule))
    error_message = "server_start_schedule must be a cron(...) or rate(...) expression."
  }
}

variable "server_stop_schedule" {
  description = "EventBridge Scheduler expression for stopping the server."
  type        = string
  default     = "cron(0 2 ? * SAT,SUN,MON *)"

  validation {
    condition     = can(regex("^(cron\\(.+\\)|rate\\(.+\\))$", var.server_stop_schedule))
    error_message = "server_stop_schedule must be a cron(...) or rate(...) expression."
  }
}

variable "schedule_timezone" {
  description = "IANA time zone used by the server start and stop schedules."
  type        = string
  default     = "America/Chicago"

  validation {
    condition     = length(trimspace(var.schedule_timezone)) > 0
    error_message = "schedule_timezone must not be empty."
  }
}

variable "whitelist_enabled" {
  description = "Require players to be on the Minecraft whitelist."
  type        = bool
  default     = true
}

variable "whitelist_usernames" {
  description = "Minecraft Java usernames to resolve and add to the whitelist on first boot."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for username in var.whitelist_usernames :
      can(regex("^[A-Za-z0-9_]{1,16}$", username))
    ])
    error_message = "Each whitelist username must be 1-16 letters, numbers, or underscores."
  }
}

variable "motd" {
  description = "Message shown in the server list."
  type        = string
  default     = "A Minecraft server on AWS"

  validation {
    condition     = !can(regex("[\\r\\n]", var.motd))
    error_message = "motd must not contain newline characters."
  }
}

variable "gamemode" {
  description = "Default player game mode."
  type        = string
  default     = "survival"

  validation {
    condition     = contains(["survival", "creative", "adventure", "spectator"], var.gamemode)
    error_message = "gamemode must be survival, creative, adventure, or spectator."
  }
}

variable "difficulty" {
  description = "Server difficulty."
  type        = string
  default     = "normal"

  validation {
    condition     = contains(["peaceful", "easy", "normal", "hard"], var.difficulty)
    error_message = "difficulty must be peaceful, easy, normal, or hard."
  }
}

variable "max_players" {
  description = "Maximum number of simultaneous players."
  type        = number
  default     = 10

  validation {
    condition     = var.max_players >= 1 && var.max_players <= 100
    error_message = "max_players must be between 1 and 100."
  }
}

variable "pvp" {
  description = "Allow player-versus-player combat."
  type        = bool
  default     = true
}

variable "online_mode" {
  description = "Verify players through Mojang/Microsoft authentication."
  type        = bool
  default     = true
}
