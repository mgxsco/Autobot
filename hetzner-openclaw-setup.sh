#!/bin/bash
# =============================================================================
# Hetzner VPS + OpenClaw Automated Setup Script
# =============================================================================
# This script:
# 1. Installs the Hetzner CLI (hcloud)
# 2. Creates a VPS on Hetzner
# 3. Installs OpenClaw on the VPS
# 4. Configures the OpenClaw daemon
# =============================================================================

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration - Modify these as needed
SERVER_NAME="${SERVER_NAME:-openclaw-server}"
SERVER_TYPE="${SERVER_TYPE:-cx22}"  # 2 vCPU, 4GB RAM - good for OpenClaw
SERVER_IMAGE="${SERVER_IMAGE:-ubuntu-24.04}"
SERVER_LOCATION="${SERVER_LOCATION:-nbg1}"  # Nuremberg datacenter
SSH_KEY_NAME="${SSH_KEY_NAME:-openclaw-key}"

# Functions
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

check_dependencies() {
    log_info "Checking dependencies..."

    # Check for curl
    if ! command -v curl &> /dev/null; then
        log_error "curl is required but not installed. Please install curl first."
        exit 1
    fi

    # Check for ssh-keygen
    if ! command -v ssh-keygen &> /dev/null; then
        log_error "ssh-keygen is required but not installed. Please install openssh-client."
        exit 1
    fi

    log_success "All dependencies satisfied"
}

install_hcloud() {
    log_info "Checking for hcloud CLI..."

    if command -v hcloud &> /dev/null; then
        log_success "hcloud is already installed: $(hcloud version)"
        return 0
    fi

    log_info "Installing hcloud CLI..."

    # Detect OS and install accordingly
    if [[ "$OSTYPE" == "darwin"* ]]; then
        # macOS
        if command -v brew &> /dev/null; then
            brew install hcloud
        else
            log_error "Homebrew is required on macOS. Install from https://brew.sh"
            exit 1
        fi
    elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
        # Linux
        HCLOUD_VERSION=$(curl -s https://api.github.com/repos/hetznercloud/cli/releases/latest | grep '"tag_name"' | sed -E 's/.*"v([^"]+)".*/\1/')

        if [[ -z "$HCLOUD_VERSION" ]]; then
            log_error "Failed to fetch latest hcloud version"
            exit 1
        fi

        log_info "Downloading hcloud v${HCLOUD_VERSION}..."

        ARCH=$(uname -m)
        if [[ "$ARCH" == "x86_64" ]]; then
            ARCH="amd64"
        elif [[ "$ARCH" == "aarch64" ]]; then
            ARCH="arm64"
        fi

        curl -sL "https://github.com/hetznercloud/cli/releases/download/v${HCLOUD_VERSION}/hcloud-linux-${ARCH}.tar.gz" -o /tmp/hcloud.tar.gz
        tar -xzf /tmp/hcloud.tar.gz -C /tmp
        sudo mv /tmp/hcloud /usr/local/bin/
        sudo chmod +x /usr/local/bin/hcloud
        rm /tmp/hcloud.tar.gz
    else
        log_error "Unsupported OS: $OSTYPE"
        exit 1
    fi

    log_success "hcloud installed: $(hcloud version)"
}

configure_hcloud() {
    log_info "Configuring hcloud..."

    # Check if already configured
    if hcloud context active &> /dev/null; then
        CONTEXT=$(hcloud context active)
        log_success "hcloud already configured with context: $CONTEXT"
        read -p "Use existing context? [Y/n]: " use_existing
        if [[ "$use_existing" =~ ^[Yy]?$ ]]; then
            return 0
        fi
    fi

    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  You need a Hetzner Cloud API token."
    echo "  1. Go to: https://console.hetzner.cloud/projects"
    echo "  2. Select your project (or create one)"
    echo "  3. Go to Security → API Tokens → Generate API Token"
    echo "  4. Give it Read & Write permissions"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    read -sp "Enter your Hetzner API Token: " HETZNER_TOKEN
    echo ""

    if [[ -z "$HETZNER_TOKEN" ]]; then
        log_error "API token is required"
        exit 1
    fi

    # Create context
    hcloud context create openclaw <<< "$HETZNER_TOKEN"
    hcloud context use openclaw

    log_success "hcloud configured successfully"
}

setup_ssh_key() {
    log_info "Setting up SSH key..."

    SSH_KEY_PATH="$HOME/.ssh/${SSH_KEY_NAME}"

    # Check if key already exists in Hetzner
    if hcloud ssh-key describe "$SSH_KEY_NAME" &> /dev/null; then
        log_success "SSH key '$SSH_KEY_NAME' already exists in Hetzner"

        # Check if we have the local key
        if [[ -f "${SSH_KEY_PATH}" ]]; then
            log_success "Local SSH key found at ${SSH_KEY_PATH}"
            return 0
        else
            log_warning "Local SSH key not found. You may need to use a different key."
            read -p "Enter path to your SSH private key (or press Enter to generate new): " custom_key
            if [[ -n "$custom_key" ]] && [[ -f "$custom_key" ]]; then
                SSH_KEY_PATH="$custom_key"
                return 0
            fi
        fi
    fi

    # Generate new key if needed
    if [[ ! -f "${SSH_KEY_PATH}" ]]; then
        log_info "Generating new SSH key pair..."
        ssh-keygen -t ed25519 -f "${SSH_KEY_PATH}" -N "" -C "openclaw@hetzner"
        log_success "SSH key generated at ${SSH_KEY_PATH}"
    fi

    # Upload to Hetzner
    if ! hcloud ssh-key describe "$SSH_KEY_NAME" &> /dev/null; then
        log_info "Uploading SSH key to Hetzner..."
        hcloud ssh-key create --name "$SSH_KEY_NAME" --public-key-from-file "${SSH_KEY_PATH}.pub"
        log_success "SSH key uploaded to Hetzner"
    fi
}

create_server() {
    log_info "Creating Hetzner VPS..."

    # Check if server already exists
    if hcloud server describe "$SERVER_NAME" &> /dev/null; then
        log_warning "Server '$SERVER_NAME' already exists"
        read -p "Delete and recreate? [y/N]: " recreate
        if [[ "$recreate" =~ ^[Yy]$ ]]; then
            log_info "Deleting existing server..."
            hcloud server delete "$SERVER_NAME"
            sleep 5
        else
            SERVER_IP=$(hcloud server ip "$SERVER_NAME")
            log_success "Using existing server at $SERVER_IP"
            return 0
        fi
    fi

    log_info "Creating server '$SERVER_NAME'..."
    log_info "  Type: $SERVER_TYPE"
    log_info "  Image: $SERVER_IMAGE"
    log_info "  Location: $SERVER_LOCATION"

    hcloud server create \
        --name "$SERVER_NAME" \
        --type "$SERVER_TYPE" \
        --image "$SERVER_IMAGE" \
        --location "$SERVER_LOCATION" \
        --ssh-key "$SSH_KEY_NAME"

    SERVER_IP=$(hcloud server ip "$SERVER_NAME")
    log_success "Server created with IP: $SERVER_IP"

    # Wait for server to be ready
    log_info "Waiting for server to be ready..."
    sleep 30

    # Wait for SSH to be available
    log_info "Waiting for SSH to become available..."
    for i in {1..30}; do
        if ssh -o StrictHostKeyChecking=no -o ConnectTimeout=5 -i "${SSH_KEY_PATH}" root@"$SERVER_IP" "echo 'SSH ready'" 2>/dev/null; then
            log_success "SSH is ready"
            break
        fi
        echo -n "."
        sleep 5
    done
    echo ""
}

install_openclaw_on_server() {
    SERVER_IP=$(hcloud server ip "$SERVER_NAME")
    log_info "Installing OpenClaw on server $SERVER_IP..."

    # Create installation script
    cat > /tmp/install_openclaw.sh << 'INSTALL_SCRIPT'
#!/bin/bash
set -e

echo "=== Updating system ==="
apt-get update
apt-get upgrade -y

echo "=== Installing dependencies ==="
apt-get install -y curl git build-essential

echo "=== Installing Node.js 22 ==="
curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
apt-get install -y nodejs

echo "=== Verifying Node.js installation ==="
node --version
npm --version

echo "=== Installing pnpm ==="
npm install -g pnpm

echo "=== Installing OpenClaw ==="
npm install -g openclaw@latest

echo "=== Creating OpenClaw user ==="
if ! id "openclaw" &>/dev/null; then
    useradd -m -s /bin/bash openclaw
fi

echo "=== Setting up OpenClaw directory ==="
mkdir -p /home/openclaw/.openclaw
chown -R openclaw:openclaw /home/openclaw

echo "=== OpenClaw installed successfully ==="
openclaw --version || echo "OpenClaw installed (version check may require config)"

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  OpenClaw has been installed!"
echo "  "
echo "  Next steps:"
echo "  1. SSH into the server: ssh root@$(hostname -I | awk '{print $1}')"
echo "  2. Switch to openclaw user: su - openclaw"
echo "  3. Run the onboarding wizard: openclaw onboard --install-daemon"
echo "  4. Follow the prompts to configure your AI provider and channels"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
INSTALL_SCRIPT

    # Copy and execute installation script
    log_info "Copying installation script to server..."
    scp -o StrictHostKeyChecking=no -i "${SSH_KEY_PATH}" /tmp/install_openclaw.sh root@"$SERVER_IP":/tmp/

    log_info "Running installation script (this may take a few minutes)..."
    ssh -o StrictHostKeyChecking=no -i "${SSH_KEY_PATH}" root@"$SERVER_IP" "chmod +x /tmp/install_openclaw.sh && /tmp/install_openclaw.sh"

    rm /tmp/install_openclaw.sh
    log_success "OpenClaw installed on server"
}

setup_firewall() {
    SERVER_IP=$(hcloud server ip "$SERVER_NAME")
    log_info "Configuring firewall..."

    ssh -o StrictHostKeyChecking=no -i "${SSH_KEY_PATH}" root@"$SERVER_IP" << 'FIREWALL_SCRIPT'
# Install ufw if not present
apt-get install -y ufw

# Configure firewall rules
ufw default deny incoming
ufw default allow outgoing
ufw allow ssh
ufw allow 18789/tcp  # OpenClaw Gateway
ufw allow 443/tcp    # HTTPS (for webhooks)

# Enable firewall
echo "y" | ufw enable

ufw status
FIREWALL_SCRIPT

    log_success "Firewall configured"
}

create_systemd_service() {
    SERVER_IP=$(hcloud server ip "$SERVER_NAME")
    log_info "Creating systemd service for OpenClaw..."

    ssh -o StrictHostKeyChecking=no -i "${SSH_KEY_PATH}" root@"$SERVER_IP" << 'SERVICE_SCRIPT'
cat > /etc/systemd/system/openclaw.service << 'EOF'
[Unit]
Description=OpenClaw Gateway
After=network.target

[Service]
Type=simple
User=openclaw
WorkingDirectory=/home/openclaw
ExecStart=/usr/bin/openclaw gateway --port 18789
Restart=always
RestartSec=10
Environment=NODE_ENV=production

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable openclaw

echo "Systemd service created. It will start after you run 'openclaw onboard'."
SERVICE_SCRIPT

    log_success "Systemd service created"
}

print_summary() {
    SERVER_IP=$(hcloud server ip "$SERVER_NAME")

    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo -e "  ${GREEN}✓ Setup Complete!${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo "  Server Details:"
    echo "  ├─ Name: $SERVER_NAME"
    echo "  ├─ IP: $SERVER_IP"
    echo "  ├─ Type: $SERVER_TYPE"
    echo "  └─ Location: $SERVER_LOCATION"
    echo ""
    echo "  SSH Access:"
    echo "  └─ ssh -i ${SSH_KEY_PATH} root@${SERVER_IP}"
    echo ""
    echo "  Next Steps:"
    echo "  1. SSH into your server:"
    echo "     ssh -i ${SSH_KEY_PATH} root@${SERVER_IP}"
    echo ""
    echo "  2. Switch to the openclaw user:"
    echo "     su - openclaw"
    echo ""
    echo "  3. Run the onboarding wizard:"
    echo "     openclaw onboard --install-daemon"
    echo ""
    echo "  4. Configure your AI provider (Anthropic recommended):"
    echo "     - Get API key from: https://console.anthropic.com"
    echo "     - Or use Claude Pro/Max subscription"
    echo ""
    echo "  5. Connect your channels (WhatsApp, Telegram, Discord, etc.)"
    echo ""
    echo "  6. Start the daemon:"
    echo "     systemctl start openclaw"
    echo ""
    echo "  7. Access the dashboard:"
    echo "     http://${SERVER_IP}:18789"
    echo "     (or run 'openclaw dashboard' on the server)"
    echo ""
    echo "  Useful Commands:"
    echo "  ├─ Check status: systemctl status openclaw"
    echo "  ├─ View logs: journalctl -u openclaw -f"
    echo "  ├─ Restart: systemctl restart openclaw"
    echo "  └─ Health check: openclaw doctor"
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}

# Main execution
main() {
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  Hetzner VPS + OpenClaw Automated Setup"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    check_dependencies
    install_hcloud
    configure_hcloud
    setup_ssh_key
    create_server
    install_openclaw_on_server
    setup_firewall
    create_systemd_service
    print_summary
}

# Run main function
main "$@"
