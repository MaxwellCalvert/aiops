#!/usr/bin/env bash
set -euo pipefail

export PATH="/usr/local/sessionmanagerplugin/bin:$PATH"

INSTANCE_ID="$(terraform output -raw instance_id)"

aws ssm start-session \
  --target "$INSTANCE_ID" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["8080"],"localPortNumber":["8080"]}'
