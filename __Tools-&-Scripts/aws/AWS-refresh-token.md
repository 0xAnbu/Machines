Given you have a profile that can assume another identity. This script automates the configuration of a new profile with the assumed identity, if the profile already exists it just refreshes the token.
```sh
#!/bin/bash

set -euo pipefail

# Usage:
# ./aws-assume-role.sh <ROLE_ARN> <PROFILE_NAME> [SOURCE_PROFILE]

ROLE_ARN="${1:?Usage: $0 <ROLE_ARN> <PROFILE_NAME> [SOURCE_PROFILE]}"
PROFILE_NAME="${2:?Profile name is required}"
SOURCE_PROFILE="${3:-default}"

SESSION_NAME="automated-session"

# Check dependencies
for cmd in aws jq; do
    if ! command -v "$cmd" &>/dev/null; then
        echo "Error: $cmd is required."
        exit 1
    fi
done

echo "Assuming role: $ROLE_ARN"
echo "Using source profile: $SOURCE_PROFILE"

# Request temporary credentials
CREDENTIALS=$(aws sts assume-role \
    --role-arn "$ROLE_ARN" \
    --role-session-name "$SESSION_NAME" \
    --profile "$SOURCE_PROFILE" \
    --output json)

# Extract credentials
ACCESS_KEY=$(echo "$CREDENTIALS" | jq -r '.Credentials.AccessKeyId')
SECRET_KEY=$(echo "$CREDENTIALS" | jq -r '.Credentials.SecretAccessKey')
SESSION_TOKEN=$(echo "$CREDENTIALS" | jq -r '.Credentials.SessionToken')
EXPIRATION=$(echo "$CREDENTIALS" | jq -r '.Credentials.Expiration')

# Validate credentials
if [[ -z "$ACCESS_KEY" || "$ACCESS_KEY" == "null" ]]; then
    echo "Error: Could not retrieve AWS credentials."
    exit 1
fi

# Configure AWS profile (create or update)
aws configure set aws_access_key_id "$ACCESS_KEY" \
    --profile "$PROFILE_NAME"

aws configure set aws_secret_access_key "$SECRET_KEY" \
    --profile "$PROFILE_NAME"

aws configure set aws_session_token "$SESSION_TOKEN" \
    --profile "$PROFILE_NAME"

# Clean up sensitive variables
unset ACCESS_KEY SECRET_KEY SESSION_TOKEN CREDENTIALS

echo ""
echo "======================================"
echo " AWS profile successfully configured"
echo "======================================"
echo "Profile:    $PROFILE_NAME"
echo "Role ARN:   $ROLE_ARN"
echo "Expiration: $EXPIRATION"
echo ""
echo "To use this profile:"
echo "export AWS_PROFILE=$PROFILE_NAME"
echo ""
echo "Or execute:"
echo "aws sts get-caller-identity --profile $PROFILE_NAME"
```

---
