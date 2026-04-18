#!/bin/bash

# Define your NTP server here
NTP_SERVER="192.168.3.1" # <--- IMPORTANT: REPLACE THIS!

echo "Updating package list and installing chrony..."
apt update -y
if [ $? -ne 0 ]; then
    echo "Error: apt update failed. Check your container's internet connection."
    exit 1
fi

apt install -y chrony
if [ $? -ne 0 ]; then
    echo "Error: Failed to install chrony. Exiting."
    echo "Ensure your apt sources are correct and you have network access."
    exit 1
fi

echo "--------------------------------------------------"
echo "Configuring chrony to use $NTP_SERVER..."
# Stop chronyd to edit config
systemctl stop chrony

# Backup existing chrony.conf (if any)
cp /etc/chrony/chrony.conf /etc/chrony/chrony.conf.bak

# Create a minimal chrony.conf for testing
cat <<EOF > /etc/chrony/chrony.conf
# This is a minimal chrony.conf for testing NTP connectivity.
server $NTP_SERVER iburst
driftfile /var/lib/chrony/drift
makestep 1.0 3
rtcsync
EOF

echo "Starting/restarting chrony service..."
systemctl start chrony
if [ $? -ne 0 ]; then
    echo "Error: Failed to start chrony service. Check logs (journalctl -xeu chrony)."
    exit 1
fi

echo "Waiting a moment for chrony to attempt synchronization..."
sleep 5 # Give chrony a few seconds to poll the server

echo "--------------------------------------------------"
echo "Checking chrony status for $NTP_SERVER:"
echo "--------------------------------------------------"

# --- Test 1: chronyc sources (shows configured NTP sources and their status) ---
echo "1. Output of 'chronyc sources':"
echo "   Look for your '$NTP_SERVER'. '^*' indicates synchronized, '^+'' good candidate."
echo "   '?' means unknown or inaccessible."
chronyc sources -v

echo "--------------------------------------------------"

# --- Test 2: chronyc tracking (shows overall synchronization status) ---
echo "2. Output of 'chronyc tracking':"
echo "   Look for 'Reference ID' (should be your server's ID/IP if synced)."
echo "   'Leap status' should be 'Normal'."
chronyc tracking

echo "--------------------------------------------------"

# --- Test 3: chronyc ntpdata (detailed info for a specific source) ---
echo "3. Output of 'chronyc ntpdata $NTP_SERVER':"
echo "   This gives detailed NTP data for the specified server, including success/failure."
chronyc ntpdata $NTP_SERVER

echo "--------------------------------------------------"

# --- Test 4: chronyc activity (shows how many sources are online/offline) ---
echo "4. Output of 'chronyc activity':"
echo "   Should show your source as 'online'."
chronyc activity

echo "--------------------------------------------------"

echo "Troubleshooting Tips for chrony:"
echo "If chrony is not synchronizing:"
echo "  - Verify '$NTP_SERVER' is correct."
echo "  - Check firewall: Ensure UDP port 123 is open from the container to the NTP server."
echo "    You can test with: nc -uzv $NTP_SERVER 123"
echo "  - Check chrony logs: journalctl -xeu chrony"
echo "  - Ensure the NTP server itself is running and serving time."
echo "  - For a quick manual sync attempt: chronyc makestep"

echo "--------------------------------------------------"
echo "Chrony connectivity test complete."

# Clean up (optional: restore original chrony.conf)
# mv /etc/chrony/chrony.conf.bak /etc/chrony/chrony.conf
# systemctl restart chrony
