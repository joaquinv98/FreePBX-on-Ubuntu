# FreePBX 17 & Asterisk 21 Installer for Ubuntu 24.04 (Noble)

This script provides a **fully automated, "clean room" installation** of FreePBX 17 and Asterisk 21 on **Ubuntu 24.04 LTS**.

Standard FreePBX 17 installers are designed for Debian 12. Trying to run them on Ubuntu 24.04 typically results in repository conflicts, PHP version mismatches (Ubuntu 24.04 uses PHP 8.3, FreePBX needs 8.2), and missing dependencies.

This script solves those issues by compiling Asterisk from source and manually configuring the environment with specific patches for modern VoIP requirements.

## 🚀 Features & Fixes

This is not just a basic installer. It includes critical patches for real-world production use:

* **OS Compatibility:** Fixes repository clashes between Ubuntu Noble and Debian Bookworm.
* **PHP 8.2 Stack:** Installs PHP 8.2 via PPA (co-existing safely with system defaults) to meet FreePBX requirements.
* **Asterisk 21 Compilation:** Builds Asterisk 21 from source with:
    * **SRTP Support:** Enables encrypted calls (TLS/SRTP).
    * **Opus Codec:** Compiles and installs the high-quality Opus codec (and `ogg_opus` format).
    * **MP3 Support:** Enables MP3 source handling for Music on Hold.
* **IonCube Loader:** Automatically installs and configures IonCube for PHP 8.2 with **Priority 00 linking** (essential to prevent loading order errors with OpCache).
* **Permission Fixes:**
    * Switches Apache user/group to `asterisk`.
    * Fixes `HTTP 500` errors by correcting PHP Session directory permissions (`/var/lib/php/sessions`).
    * Enables global Apache `AllowOverride` to fix UCP security warnings.
* **Twilio TLS Fix:** Applies a permanent PJSIP configuration override (`verify_server=no`) to allow connections to SIP providers using **Wildcard Certificates** (like Twilio), which Asterisk normally rejects by default.

## 📋 Prerequisites

* **OS:** A fresh installation of **Ubuntu 24.04 LTS**.
* **User:** Root access (run as `root` or `sudo -i`).
* **Internet:** Active internet connection to download sources and packages.

## 🛠️ Usage

1.  **Download the script:**
    ```bash
    wget [https://raw.githubusercontent.com/joaquinv98/FreePBX-on-Ubuntu/main/install_freepbx_master.sh](https://raw.githubusercontent.com/joaquinv98/FreePBX-on-Ubuntu/main/install_freepbx_master.sh)
    ```

2.  **Make it executable:**
    ```bash
    chmod +x install_freepbx_master.sh
    ```

3.  **Run the installer:**
    ```bash
    ./install_freepbx_master.sh
    ```

4.  **Wait:** The installation takes approximately **10-15 minutes** depending on your server's speed (compiling Asterisk takes the most time).

## 🏁 Post-Installation

Once the script finishes:

1.  **Access the Interface:**
    Open your browser and navigate to: `http://YOUR_SERVER_IP/`
2.  **Create Admin:**
    You will be prompted to create the main Administrator account.
3.  **Configure Trunks:**
    * **Twilio Users:** The script has already applied the TLS workaround. You can safely set your Trunk SIP Server to `sip.twilio.com` port `5061` with TLS transport enabled.

## 🐛 Troubleshooting

* **Logs:** Installation logs are written to `/var/log/freepbx_master_install.log`.
* **Real-time Asterisk Logs:** To watch call activity, run `asterisk -rvvv`.
* **Modules:** To check if specific Asterisk modules are loaded:
    ```bash
    asterisk -rx "module show like srtp"
    asterisk -rx "module show like opus"
    ```

## ⚠️ Disclaimer

This script modifies system files, repositories, and compilation options. It is intended for use on a **dedicated Fresh System**. Do not run this on a server that is hosting other active websites or databases, as it modifies Apache and PHP configurations significantly.
