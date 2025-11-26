#!/bin/bash

# ============================================================================
# FreePBX 17 & Asterisk 21 Master Installer for Ubuntu 24.04 (Noble)
# ============================================================================
# INCLUDES FIXES FOR:
# - Ubuntu/Debian repo conflicts
# - PHP 8.2 IonCube Loader (Priority 00)
# - SRTP (Encryption) Support
# - Opus Codec Support
# - Apache User/Group Permissions
# - PHP Session Permissions (Error 500 fix)
# - Twilio/Wildcard Cert TLS Verification Override
# ============================================================================

set -e
exec 2>&1

LOG_FILE="/var/log/freepbx_master_install.log"

echo "==========================================================="
echo "  FreePBX 17 Master Installer for Ubuntu 24.04"
echo "  Logs will be written to: $LOG_FILE"
echo "==========================================================="

# Redirect all output to log file and screen
exec > >(tee -a "$LOG_FILE") 2>&1

# 1. ROOT CHECK
if [[ $EUID -ne 0 ]]; then
   echo "Error: This script must be run as root."
   exit 1
fi

# ----------------------------------------------------------------------------
# CLEANUP & PREP
# ----------------------------------------------------------------------------
echo "--> Cleaning up previous failed installs..."
if [ -f /etc/apt/sources.list.d/freepbx_repo.list ]; then rm -f /etc/apt/sources.list.d/freepbx_repo.list; fi
sed -i '/ftp.debian.org/d' /etc/apt/sources.list
sed -i '/deb.freepbx.org/d' /etc/apt/sources.list
sed -i '/bookworm/d' /etc/apt/sources.list
grep -l "bookworm" /etc/apt/sources.list.d/* 2>/dev/null | while read -r bad_repo; do rm -f "$bad_repo"; done
grep -l "freepbx" /etc/apt/sources.list.d/* 2>/dev/null | while read -r bad_repo; do rm -f "$bad_repo"; done

# ----------------------------------------------------------------------------
# SYSTEM DEPENDENCIES
# ----------------------------------------------------------------------------
echo "--> Updating system and installing dependencies..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get upgrade -y

# Core Utils + Build Tools + SRTP + Opus Deps + SVN + PkgConfig
apt-get install -y software-properties-common curl wget git gnupg2 build-essential \
                   net-tools sox lame fail2ban iptables-persistent \
                   subversion pkg-config libsrtp2-dev xmlstarlet unzip

# ----------------------------------------------------------------------------
# PHP 8.2 REPOSITORY
# ----------------------------------------------------------------------------
echo "--> Adding PHP 8.2 Repository..."
add-apt-repository ppa:ondrej/php -y
apt-get update

# ----------------------------------------------------------------------------
# INSTALL AMP STACK
# ----------------------------------------------------------------------------
echo "--> Installing AMP Stack..."
apt-get install -y apache2 mariadb-server mariadb-client \
                   php8.2 php8.2-cgi php8.2-cli php8.2-curl php8.2-fpm \
                   php8.2-gd php8.2-mbstring php8.2-mysql php8.2-soap \
                   php8.2-bcmath php8.2-intl php8.2-zip php8.2-xml \
                   php8.2-ldap libapache2-mod-php8.2

# Asterisk Build Dependencies
apt-get install -y libncurses5-dev libxml2-dev libsqlite3-dev \
                   uuid-dev libjansson-dev libssl-dev libedit-dev

# Node.js 18 (LTS)
echo "--> Installing Node.js 18..."
curl -fsSL https://deb.nodesource.com/setup_18.x | bash -
apt-get install -y nodejs

# ----------------------------------------------------------------------------
# CONFIGURE APACHE & PHP
# ----------------------------------------------------------------------------
echo "--> Configuring Apache and PHP..."
sed -i 's/memory_limit = 128M/memory_limit = 512M/g' /etc/php/8.2/apache2/php.ini
sed -i 's/upload_max_filesize = 2M/upload_max_filesize = 120M/g' /etc/php/8.2/apache2/php.ini
sed -i 's/post_max_size = 8M/post_max_size = 120M/g' /etc/php/8.2/apache2/php.ini
sed -i 's/max_execution_time = 30/max_execution_time = 3600/g' /etc/php/8.2/apache2/php.ini
sed -i 's/;date.timezone =/date.timezone = UTC/g' /etc/php/8.2/apache2/php.ini

# Enable Overrides Globally (Fixes UCP Security Warning)
sed -i '/<Directory \/var\/www\/>/,/<\/Directory>/ s/AllowOverride None/AllowOverride All/' /etc/apache2/apache2.conf
a2enmod rewrite headers

# ----------------------------------------------------------------------------
# ASTERISK SETUP
# ----------------------------------------------------------------------------
echo "--> Setting up Asterisk user..."
adduser --system --group --home /var/lib/asterisk --no-create-home --gecos "Asterisk PBX" asterisk
usermod -a -G dialout,audio asterisk

echo "--> Downloading Asterisk 21..."
cd /usr/src
rm -rf asterisk-21*
wget http://downloads.asterisk.org/pub/telephony/asterisk/asterisk-21-current.tar.gz
tar xvfz asterisk-21-current.tar.gz
cd asterisk-21.*

echo "--> Configuring Asterisk..."
# Download mp3 sources (allow fail)
contrib/scripts/get_mp3_source.sh || true

./configure --with-jansson-bundled --with-pjproject-bundled

echo "--> Enabling Modules (SRTP, Opus, MP3)..."
make menuselect.makeopts
menuselect/menuselect --enable format_mp3 menuselect.makeopts
menuselect/menuselect --enable res_srtp menuselect.makeopts
menuselect/menuselect --enable codec_opus menuselect.makeopts
menuselect/menuselect --enable format_ogg_opus menuselect.makeopts
menuselect/menuselect --enable CORE-SOUNDS-EN-WAV --enable CORE-SOUNDS-EN-ULAW menuselect.makeopts

echo "--> Compiling Asterisk (5-10 mins)..."
make -j$(nproc)
make install
make config
make samples
ldconfig

# Permissions
chown -R asterisk. /var/lib/asterisk
chown -R asterisk. /etc/asterisk
chown -R asterisk. /var/log/asterisk
chown -R asterisk. /var/spool/asterisk
chown -R asterisk. /usr/lib/asterisk

# Config Updates
sed -i 's/^;runuser/runuser/' /etc/asterisk/asterisk.conf
sed -i 's/^;rungroup/rungroup/' /etc/asterisk/asterisk.conf

# Hammer Method: Force Disable TLS Verification for Twilio Wildcards
echo "--> Applying PJSIP TLS Verification Override..."
cat <<EOF > /etc/asterisk/pjsip.transports_custom_post.conf
[0.0.0.0-tls](+)
verify_server=no
verify_client=no
method=tlsv1_2
EOF
chown asterisk:asterisk /etc/asterisk/pjsip.transports_custom_post.conf
chmod 640 /etc/asterisk/pjsip.transports_custom_post.conf

systemctl enable asterisk
systemctl start asterisk

# ----------------------------------------------------------------------------
# IONCUBE INSTALLATION (PHP 8.2)
# ----------------------------------------------------------------------------
echo "--> Installing IonCube Loader..."
cd /tmp
wget https://downloads.ioncube.com/loader_downloads/ioncube_loaders_lin_x86-64.tar.gz
tar -xvzf ioncube_loaders_lin_x86-64.tar.gz

# Find extension directory dynamically
PHP_EXT_DIR=$(php -i | grep extension_dir | awk '{print $3}')
cp ioncube/ioncube_loader_lin_8.2.so "$PHP_EXT_DIR/"

# Create config
echo "zend_extension=ioncube_loader_lin_8.2.so" > /etc/php/8.2/mods-available/ioncube.ini

# Force Priority 00 Linking (Must load before OpCache)
ln -sf /etc/php/8.2/mods-available/ioncube.ini /etc/php/8.2/cli/conf.d/00-ioncube.ini
ln -sf /etc/php/8.2/mods-available/ioncube.ini /etc/php/8.2/apache2/conf.d/00-ioncube.ini

# ----------------------------------------------------------------------------
# FREEPBX INSTALLATION
# ----------------------------------------------------------------------------
echo "--> Downloading FreePBX 17..."
cd /usr/src
wget http://mirror.freepbx.org/modules/packages/freepbx/freepbx-17.0-latest.tgz
tar xfz freepbx-17.0-latest.tgz
cd freepbx

echo "--> Installing FreePBX..."
systemctl enable mariadb
systemctl start mariadb

./install -n --dbuser root --dbpass "" --user asterisk --group asterisk --webroot /var/www/html

# ----------------------------------------------------------------------------
# FINAL CLEANUP & PERMISSIONS (CRITICAL)
# ----------------------------------------------------------------------------
echo "--> Finalizing setup and permissions..."
fwconsole ma installall
fwconsole chown
fwconsole reload

# Apache User Switch
sed -i 's/export APACHE_RUN_USER=.*/export APACHE_RUN_USER=asterisk/' /etc/apache2/envvars
sed -i 's/export APACHE_RUN_GROUP=.*/export APACHE_RUN_GROUP=asterisk/' /etc/apache2/envvars

# Permissions Fix
chown -R asterisk:asterisk /var/www/html
chown -R asterisk:asterisk /var/log/apache2
chown -R asterisk:asterisk /var/lib/apache2
chown -R asterisk:asterisk /var/run/apache2
chown -R asterisk:asterisk /etc/apache2

# PHP Session Fix
mkdir -p /var/lib/php/sessions
chown -R asterisk:asterisk /var/lib/php
chmod 770 /var/lib/php/sessions

# Config Security
if [ -f /etc/freepbx.conf ]; then
    chown asterisk:asterisk /etc/freepbx.conf
    chmod 640 /etc/freepbx.conf
fi

# Remove default page
rm -f /var/www/html/index.html

systemctl restart apache2

echo "==========================================================="
echo "  INSTALLATION COMPLETE"
echo "==========================================================="
echo "  You can access FreePBX at: http://$(hostname -I | cut -d' ' -f1)/"
echo "  Default Login: Configure Admin user on first visit."
echo "  Opus Codec: Installed"
echo "  SRTP Encryption: Installed"
echo "  IonCube: Installed (Priority 00)"
echo "  Twilio TLS Fix: Applied"
echo "==========================================================="
