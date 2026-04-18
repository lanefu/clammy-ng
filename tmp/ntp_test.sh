#!/bin/bash

# Define your NTP server here
NTP_SERVER="192.168.3.1" # <--- IMPORTANT: REPLACE THIS WITH YOUR NTP SERVER!

# --- Basic Setup and Installation ---
echo "Updating package list..."
apt update -y
if [ $? -ne 0 ]; then
  echo "Error: apt update failed. Check your container's internet connection."
  exit 1
fi

echo "Installing NTP utilities (ntp package for ntpq, sntp for quick check)..."
# 'ntp' package provides 'ntpq' and 'ntpd'
# 'sntp' provides a simple NTP client for one-shot queries
apt install -y ntp sntp
if [ $? -ne 0 ]; then
  echo "Error: Failed to install ntp or sntp. Exiting."
  echo "Ensure your apt sources are correct and you have network access."
  exit 1
fi

echo "--------------------------------------------------"
echo "Testing NTP server: $NTP_SERVER"
echo "--------------------------------------------------"

# --- Test 1: Quick Query with sntp (Modern ntpdate equivalent) ---
echo "Attempting a quick time query with $NTP_SERVER using sntp..."
echo "This will show if the server is reachable and responsive for a one-time query."
sntp -s $NTP_SERVER
if [ $? -eq 0 ]; then
  echo "sntp successfully queried $NTP_SERVER. Time query seems possible."
else
  echo "Error: sntp failed to query $NTP_SERVER. Possible issues:"
  echo "  - Server IP/hostname is incorrect or unreachable."
  echo "  - Firewall blocking UDP port 123 (NTP)."
  echo "  - NTP server is not running or misconfigured."
fi

echo "--------------------------------------------------"

# --- Test 2: Detailed Peer Information with ntpq ---
echo "Getting detailed peer information from $NTP_SERVER using ntpq -p..."
echo "This provides more insight into the server's status and its own peers."
# ntpq -c pe is good for a specific server if ntpd isn't running locally pointing to it
# However, if ntpd *were* running and configured, ntpq -p would show its peers.
# For a direct query, we need to tell ntpq to query a specific host.
# ntpq uses port 123/udp, just like ntp, so it's a good test of the server.
ntpq -c rv $NTP_SERVER # 'rv' requests remote variables, which checks basic server responsiveness
if [ $? -eq 0 ]; then
  echo "ntpq -c rv successfully executed. This indicates the server is responsive to NTP queries."
else
  echo "Error: ntpq -c rv failed to query $NTP_SERVER. This could indicate a deeper NTP service issue."
fi

# Let's also try 'ntpq -p' against localhost (if ntpd were running and configured)
# This part is more for illustration of how you'd check a running local ntpd.
echo "--------------------------------------------------"
echo "Checking local NTP peers (if ntpd were configured and running):"
echo " (This might not show your server unless ntpd is configured to use it)"
ntpq -p
if [ $? -ne 0 ]; then
  echo "Note: 'ntpq -p' failed, likely because no local ntpd service is running or configured yet."
fi

echo "--------------------------------------------------"

# --- Test 3: System Time Status with timedatectl ---
echo "Checking current system time status with timedatectl..."
timedatectl status
echo "Look for 'NTP synchronized: yes' (if systemd-timesyncd or ntpd is active) and 'System clock synchronized: yes'."

echo "--------------------------------------------------"

# --- Information about persistent NTP service ---
echo "Note on persistent NTP service:"
echo "The 'sntp' command is for one-time queries. For continuous time synchronization,"
echo "Debian typically uses 'systemd-timesyncd' by default for basic needs,"
echo "or the full 'ntpd' service (from the 'ntp' package) for more advanced setups or serving time."

echo "If you want to configure 'ntpd' to continuously sync with '$NTP_SERVER',"
echo "you would edit /etc/ntp.conf and add/modify server lines like this:"
echo "---"
echo "server $NTP_SERVER iburst prefer"
echo "driftfile /var/lib/ntp/ntp.drift"
echo "restrict default kod limited nomodify nopeer noquery"
echo "restrict -6 default kod limited nomodify nopeer noquery"
echo "restrict 127.0.0.1"
echo "restrict -6 ::1"
echo "---"
echo "After modifying /etc/ntp.conf, you would restart the ntpd service (e.g., systemctl restart ntp)."
echo "You can then monitor with 'ntpq -p' to see the synchronization status of the running ntpd."

echo "--------------------------------------------------"
echo "NTP server test complete."

