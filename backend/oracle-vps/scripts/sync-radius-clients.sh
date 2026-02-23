#!/bin/bash
# ============================================================
# FILE: oracle-vps/scripts/sync-radius-clients.sh
# Syncs NAS clients from the backend API to FreeRADIUS
# Run via cron every 5 minutes
# ============================================================

BACKEND_URL="https://your-app.onrender.com"
API_KEY="YOUR_RADIUS_API_SECRET_KEY_HERE"
CLIENTS_DIR="/etc/freeradius/3.0/clients.d"

# Create clients directory if not exists
sudo mkdir -p "$CLIENTS_DIR"

# Ensure clients.d is included in radiusd.conf
if ! grep -q 'clients.d' /etc/freeradius/3.0/radiusd.conf; then
    echo '$INCLUDE clients.d/' | sudo tee -a /etc/freeradius/3.0/radiusd.conf
fi

# Fetch active routers from API
ROUTERS=$(curl -s -H "Authorization: Bearer $API_KEY" \
    "$BACKEND_URL/api/radius/clients")

if [ $? -ne 0 ] || [ -z "$ROUTERS" ]; then
    echo "Failed to fetch routers from API"
    exit 1
fi

# Clear existing dynamic clients
sudo rm -f "$CLIENTS_DIR"/tenant_*.conf

# Generate client configs
echo "$ROUTERS" | jq -c '.[]' | while read -r router; do
    NAS_IP=$(echo "$router" | jq -r '.nas_ip_address')
    SECRET=$(echo "$router" | jq -r '.shared_secret')
    NAME=$(echo "$router" | jq -r '.name' | tr ' ' '_')
    TENANT_SLUG=$(echo "$router" | jq -r '.tenant_slug')
    NAS_ID=$(echo "$router" | jq -r '.nas_identifier')
    
    FILENAME="${CLIENTS_DIR}/tenant_${TENANT_SLUG}_${NAME}.conf"
    
    cat > "/tmp/radius_client_${NAME}.conf" << EOF
client ${TENANT_SLUG}_${NAME} {
    ipaddr = ${NAS_IP}
    secret = ${SECRET}
    shortname = ${NAS_ID}
    nas_type = mikrotik
}
EOF
    
    sudo mv "/tmp/radius_client_${NAME}.conf" "$FILENAME"
    echo "Created client config for ${TENANT_SLUG}/${NAME} (${NAS_IP})"
done

# Test configuration
sudo freeradius -XC 2>/dev/null
if [ $? -eq 0 ]; then
    echo "Configuration valid. Reloading FreeRADIUS..."
    sudo systemctl reload freeradius
else
    echo "ERROR: Invalid configuration! Not reloading."
    exit 1
fi

echo "RADIUS client sync completed at $(date)"