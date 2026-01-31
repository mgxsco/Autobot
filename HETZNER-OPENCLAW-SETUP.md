# Hetzner VPS + OpenClaw Setup

This repository includes an automated GitHub Actions workflow to deploy OpenClaw on a Hetzner VPS - all from your phone!

## Quick Start (From Phone)

### Step 1: Add Your Hetzner API Token

1. **Get your Hetzner API token:**
   - Go to [Hetzner Cloud Console](https://console.hetzner.cloud)
   - Select your project (or create one)
   - Navigate to **Security** → **API Tokens**
   - Click **Generate API Token**
   - Give it **Read & Write** permissions
   - Copy the token

2. **Add the token to GitHub:**
   - Go to this repository on GitHub
   - Navigate to **Settings** → **Secrets and variables** → **Actions**
   - Click **New repository secret**
   - Name: `HETZNER_API_TOKEN`
   - Value: Paste your Hetzner token
   - Click **Add secret**

### Step 2: Run the Workflow

1. Go to the **Actions** tab in this repository
2. Click **"Setup Hetzner VPS with OpenClaw"** in the left sidebar
3. Click the **"Run workflow"** button
4. Configure your options:
   - **Server name**: Choose a name (default: `openclaw-server`)
   - **Server type**: Select size (cx22 = 2 CPU, 4GB RAM recommended)
   - **Location**: Pick a datacenter near you
   - **Action**: Select `create`
5. Click **"Run workflow"**

### Step 3: Get Your Server Details

1. Wait for the workflow to complete (about 5-10 minutes)
2. Click on the completed workflow run
3. Scroll down to see the **Summary** with:
   - Your server's IP address
   - SSH private key to connect
   - Next steps instructions

### Step 4: Connect to Your Server

Use an SSH app on your phone like:
- **Termius** (iOS/Android) - recommended
- **JuiceSSH** (Android)
- **Prompt** (iOS)
- **Serverauditor** (iOS/Android)

Configure with:
- **Host**: Your server IP from the workflow summary
- **Username**: `root`
- **Authentication**: Paste the SSH private key from the workflow

### Step 5: Complete OpenClaw Setup

Once connected via SSH:

```bash
# Switch to the openclaw user
su - openclaw

# Run the onboarding wizard
openclaw onboard --install-daemon

# Follow the prompts to:
# 1. Set up your AI provider (Anthropic Claude recommended)
# 2. Connect channels (WhatsApp, Telegram, etc.)
# 3. Configure skills

# Exit back to root
exit

# Start the service
systemctl start openclaw

# Check status
systemctl status openclaw
```

### Step 6: Access the Dashboard

Open in your phone's browser:
```
http://YOUR_SERVER_IP:18789
```

## Server Management

### Check Server Status

1. Go to **Actions** → **Setup Hetzner VPS with OpenClaw**
2. Click **Run workflow**
3. Set **Action** to `status`
4. Run it

### Destroy Server

To delete your server and stop billing:

1. Go to **Actions** → **Setup Hetzner VPS with OpenClaw**
2. Click **Run workflow**
3. Set **Action** to `destroy`
4. Run it

## Server Types

| Type | vCPU | RAM | Storage | Monthly Cost |
|------|------|-----|---------|--------------|
| cx22 | 2 | 4 GB | 40 GB | ~€4 |
| cx32 | 4 | 8 GB | 80 GB | ~€8 |
| cx42 | 8 | 16 GB | 160 GB | ~€15 |
| cpx21 | 3 | 4 GB | 80 GB | ~€5 |
| cpx31 | 4 | 8 GB | 160 GB | ~€9 |

**Recommended**: `cx22` is sufficient for personal OpenClaw use.

## Datacenter Locations

| Code | Location |
|------|----------|
| nbg1 | Nuremberg, Germany |
| fsn1 | Falkenstein, Germany |
| hel1 | Helsinki, Finland |
| ash | Ashburn, US (Virginia) |
| hil | Hillsboro, US (Oregon) |

## Troubleshooting

### Workflow fails with "API token not set"
Make sure you added `HETZNER_API_TOKEN` as a repository secret (not an environment variable).

### Can't connect via SSH
- Wait a few minutes after server creation
- Make sure you copied the entire SSH key including `-----BEGIN` and `-----END` lines
- Try restarting your SSH app

### OpenClaw won't start
SSH in and check the logs:
```bash
journalctl -u openclaw -f
```

### Need to reconfigure OpenClaw
```bash
su - openclaw
openclaw onboard
```

## Useful Commands

| Command | Description |
|---------|-------------|
| `systemctl start openclaw` | Start the service |
| `systemctl stop openclaw` | Stop the service |
| `systemctl restart openclaw` | Restart the service |
| `systemctl status openclaw` | Check status |
| `journalctl -u openclaw -f` | View live logs |
| `openclaw doctor` | Run health check |
| `openclaw update` | Update OpenClaw |

## Links

- [OpenClaw Documentation](https://docs.openclaw.ai)
- [Hetzner Cloud Console](https://console.hetzner.cloud)
- [OpenClaw GitHub](https://github.com/openclaw/openclaw)
