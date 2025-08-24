#!/bin/bash

# teardown-instance.sh
# Tear down the existing Pentaho EC2 instance to start fresh

set -e

# Source shell configuration to get okta-aws function
if [ -f ~/.zshrc ]; then
    source ~/.zshrc
elif [ -f ~/.bashrc ]; then
    source ~/.bashrc
fi

# Configuration
ENVIRONMENT=${1:-"dev"}  # Default to dev, can specify test/prod

# Source environment configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Source input configuration
if [ ! -f "${SCRIPT_DIR}/pentaho-deployment-${ENVIRONMENT}.env" ]; then
    echo "❌ Environment file not found: pentaho-deployment-${ENVIRONMENT}.env"
    echo "Usage: $0 [dev|test|prod]"
    exit 1
fi
source "${SCRIPT_DIR}/pentaho-deployment-${ENVIRONMENT}.env"

# Source runtime state (contains instance information)
RUNTIME_STATE="${SCRIPT_DIR}/pentaho-deployment-${ENVIRONMENT}-runtime.state"
if [ ! -f "${RUNTIME_STATE}" ]; then
    echo "❌ No runtime state file found: ${RUNTIME_STATE}"
    echo "No instance to tear down for environment: ${ENVIRONMENT}"
    exit 0
fi
source "${RUNTIME_STATE}"

echo "🗑️  Tearing Down Pentaho Instance - ${ENVIRONMENT}"
echo "==========================================="
echo "📍 Instance ID: ${INSTANCE_ID}"
echo "📍 Environment: ${ENVIRONMENT}"
echo ""

# Check if instance exists and get its state
echo "🔍 Checking instance status..."
INSTANCE_STATE=$(okta-aws ${AWS_PROFILE} ec2 describe-instances \
    --region ${AWS_REGION} \
    --instance-ids ${INSTANCE_ID} \
    --query 'Reservations[0].Instances[0].State.Name' \
    --output text 2>/dev/null || echo "not-found")

if [ "$INSTANCE_STATE" = "not-found" ]; then
    echo "✅ Instance ${INSTANCE_ID} not found or already terminated"
    echo ""
    echo "🧹 Cleaning up local state files..."
    if [ -f "pentaho-deployment-${ENVIRONMENT}-runtime.state" ]; then
        rm "pentaho-deployment-${ENVIRONMENT}-runtime.state"
        echo "✅ Removed runtime state file"
    fi
    echo ""
    echo "🎯 Ready to create fresh instance:"
    echo "   ./01-create-pentaho-ec2.sh ${ENVIRONMENT}"
    exit 0
fi

echo "📊 Current instance state: ${INSTANCE_STATE}"

if [ "$INSTANCE_STATE" = "terminated" ]; then
    echo "✅ Instance is already terminated"
    echo ""
    echo "🧹 Cleaning up local state files..."
    if [ -f "pentaho-deployment-${ENVIRONMENT}-runtime.state" ]; then
        rm "pentaho-deployment-${ENVIRONMENT}-runtime.state"
        echo "✅ Removed runtime state file"
    fi
    echo ""
    echo "🎯 Ready to create fresh instance:"
    echo "   ./01-create-pentaho-ec2.sh ${ENVIRONMENT}"
    exit 0
fi

echo ""
echo "⚠️  This will PERMANENTLY DELETE the EC2 instance and all data!"
echo "   Instance: ${INSTANCE_ID} (${INSTANCE_STATE})"
echo "   IP: ${PUBLIC_IP}"
echo ""

read -p "Are you sure you want to proceed? (yes/no): " confirm

if [[ "$confirm" != "yes" ]]; then
    echo "❌ Teardown cancelled"
    exit 0
fi

echo ""
echo "🛑 Terminating EC2 instance..."

# Terminate the instance
if okta-aws ${AWS_PROFILE} ec2 terminate-instances --region ${AWS_REGION} --instance-ids ${INSTANCE_ID}; then
    echo "✅ Instance termination initiated"
    
    echo ""
    echo "⏳ Waiting for instance to terminate..."
    echo "   This may take 1-2 minutes..."
    
    # Wait for termination with timeout
    timeout=120  # 2 minutes
    elapsed=0
    while [ $elapsed -lt $timeout ]; do
        CURRENT_STATE=$(okta-aws ${AWS_PROFILE} ec2 describe-instances \
            --region ${AWS_REGION} \
            --instance-ids ${INSTANCE_ID} \
            --query 'Reservations[0].Instances[0].State.Name' \
            --output text 2>/dev/null || echo "terminated")
        
        if [ "$CURRENT_STATE" = "terminated" ]; then
            echo "✅ Instance ${INSTANCE_ID} terminated successfully"
            break
        fi
        
        echo "   Status: ${CURRENT_STATE}... waiting..."
        sleep 15
        elapsed=$((elapsed + 15))
    done
    
    # Clean up local state files
    echo ""
    echo "🧹 Cleaning up local state files..."
    if [ -f "pentaho-deployment-${ENVIRONMENT}-runtime.state" ]; then
        rm "pentaho-deployment-${ENVIRONMENT}-runtime.state"
        echo "✅ Removed runtime state file"
    fi
    
    echo ""
    echo "✅ Teardown completed successfully!"
    echo ""
    echo "🔄 Ready to create fresh instance:"
    echo "   ./01-create-pentaho-ec2.sh ${ENVIRONMENT}"
    echo "   ./02-download-pentaho-files.sh ${ENVIRONMENT}"
    echo "   ./03-build-pentaho-containers.sh ${ENVIRONMENT}"
    echo "   ./04-deploy-pentaho.sh ${ENVIRONMENT}"
    
else
    echo "❌ Failed to terminate instance via okta-aws"
    echo ""
    echo "🔧 Manual termination required:"
    echo "   1. Go to AWS EC2 Console"
    echo "   2. Find instance: ${INSTANCE_ID}"
    echo "   3. Right-click → Instance State → Terminate"
fi

echo ""
echo "📝 Note: The updated scripts use proper configuration management"
echo "   External access should work immediately after deployment!"
