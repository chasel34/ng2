#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
ANDROID_SDK_ROOT="$ANDROID_HOME"
AVD_NAME="ng2_emulator"
COMPILE_SDK_PLATFORM="platforms;android-37.0"
BUILD_TOOLS_PACKAGES=("build-tools;36.0.0" "build-tools;37.0.0")
SYSTEM_IMAGE="system-images;android-37.0;google_apis;x86_64"
CMDLINE_TOOLS_URL="https://dl.google.com/android/repository/commandlinetools-linux-17093898_latest.zip"
CMDLINE_TOOLS_SHA1="004febf4fc1c08a429c3a8bb9811ce5b48c69652"
JAVA_HOME_17="/usr/lib/jvm/java-17-openjdk-amd64"

export ANDROID_HOME ANDROID_SDK_ROOT
export DEBIAN_FRONTEND=noninteractive

install_apt_packages() {
  sudo apt-get update
  sudo apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    unzip \
    openjdk-17-jdk-headless \
    libdbus-1-3 \
    libgl1 \
    libglib2.0-0t64 \
    libnss3 \
    libpulse0 \
    libx11-6 \
    libxcb1 \
    libxcomposite1 \
    libxcursor1 \
    libxdamage1 \
    libxext6 \
    libxfixes3 \
    libxi6 \
    libxkbfile1 \
    libxrandr2 \
    libxtst6
}

configure_jdk17() {
  if [ ! -x "$JAVA_HOME_17/bin/java" ]; then
    echo "JDK 17 was not installed at $JAVA_HOME_17" >&2
    exit 1
  fi
  sudo update-alternatives --set java "$JAVA_HOME_17/bin/java"
  sudo update-alternatives --set javac "$JAVA_HOME_17/bin/javac"
  export JAVA_HOME="$JAVA_HOME_17"
  export PATH="$JAVA_HOME/bin:$PATH"
}

install_cmdline_tools() {
  local sdkmanager_bin="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
  if [ -x "$sdkmanager_bin" ]; then
    return 0
  fi

  local tmp zip extract
  tmp="$(mktemp -d)"
  zip="$tmp/commandlinetools-linux.zip"
  extract="$tmp/extract"
  curl -fsSL "$CMDLINE_TOOLS_URL" -o "$zip"
  echo "$CMDLINE_TOOLS_SHA1  $zip" | sha1sum -c -
  mkdir -p "$extract" "$ANDROID_HOME/cmdline-tools"
  unzip -q "$zip" -d "$extract"
  rm -rf "$ANDROID_HOME/cmdline-tools/latest"
  mv "$extract/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
  rm -rf "$tmp"
}

accept_sdk_licenses() {
  mkdir -p "$ANDROID_HOME/licenses"
  printf '%s\n' \
    "24333f8a63b6825ea9c5514f83c2829b004d1fee" \
    "d56f5187479451eabf01fb78af6dfcb131a6481e" \
    "24333f8a63b6825ea9c5514f83c2829b004d1fee" \
    > "$ANDROID_HOME/licenses/android-sdk-license"
  printf '%s\n' "84831b9409646a918e30573bab4c9c91346d8abd" \
    > "$ANDROID_HOME/licenses/android-sdk-preview-license"
  set +o pipefail
  yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" --licenses >/dev/null
  set -o pipefail
}

install_sdk_packages() {
  "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" --install \
    "cmdline-tools;latest" \
    "platform-tools" \
    "emulator" \
    "$COMPILE_SDK_PLATFORM" \
    "platforms;android-36" \
    "${BUILD_TOOLS_PACKAGES[@]}" \
    "$SYSTEM_IMAGE"
}

create_avd() {
  local avd_home="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
  mkdir -p "$avd_home"
  if [ ! -f "$avd_home/${AVD_NAME}.ini" ]; then
    echo no | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd \
      --name "$AVD_NAME" \
      --package "$SYSTEM_IMAGE" \
      --device "pixel_6" \
      --force
  fi

  local config="$avd_home/${AVD_NAME}.avd/config.ini"
  if [ -f "$config" ]; then
    set_avd_prop "$config" hw.keyboard yes
    set_avd_prop "$config" hw.gpu.enabled yes
    set_avd_prop "$config" hw.gpu.mode swiftshader_indirect
  fi
}

set_avd_prop() {
  local file="$1" key="$2" value="$3"
  if grep -q "^${key}=" "$file"; then
    sed -i "s|^${key}=.*|${key}=${value}|" "$file"
  else
    printf '%s=%s\n' "$key" "$value" >> "$file"
  fi
}

persist_environment() {
  local profile="/etc/profile.d/ng2-android.sh"
  sudo tee "$profile" >/dev/null <<EOF
export JAVA_HOME="$JAVA_HOME_17"
export ANDROID_HOME="$ANDROID_HOME"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="\$JAVA_HOME/bin:\$ANDROID_HOME/cmdline-tools/latest/bin:\$ANDROID_HOME/platform-tools:\$ANDROID_HOME/emulator:\$PATH"
EOF
  sudo chmod 644 "$profile"

  sudo rm -f /usr/local/bin/sdkmanager /usr/local/bin/avdmanager
  sudo tee /usr/local/bin/sdkmanager >/dev/null <<EOF
#!/usr/bin/env bash
export ANDROID_HOME="$ANDROID_HOME"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
exec "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" "\$@"
EOF
  sudo tee /usr/local/bin/avdmanager >/dev/null <<EOF
#!/usr/bin/env bash
export ANDROID_HOME="$ANDROID_HOME"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
exec "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" "\$@"
EOF
  sudo chmod 755 /usr/local/bin/sdkmanager /usr/local/bin/avdmanager
  sudo ln -sfn "$ANDROID_HOME/platform-tools/adb" /usr/local/bin/adb
  sudo ln -sfn "$ANDROID_HOME/emulator/emulator" /usr/local/bin/emulator

  if ! grep -q '^ANDROID_HOME=' /etc/environment 2>/dev/null; then
    printf 'ANDROID_HOME=%s\nANDROID_SDK_ROOT=%s\nJAVA_HOME=%s\n' \
      "$ANDROID_HOME" "$ANDROID_HOME" "$JAVA_HOME_17" | sudo tee -a /etc/environment >/dev/null
  fi

  if [ -d "$REPO_ROOT" ]; then
    printf 'sdk.dir=%s\n' "$ANDROID_HOME" > "$REPO_ROOT/local.properties"
  fi
}

configure_kvm_access() {
  if [ -e /dev/kvm ]; then
    sudo chmod 666 /dev/kvm
  fi
  if getent group kvm >/dev/null 2>&1; then
    sudo usermod -aG kvm "$(id -un)"
  fi
}

install_apt_packages
configure_jdk17
mkdir -p "$ANDROID_HOME"
install_cmdline_tools
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
accept_sdk_licenses
install_sdk_packages
create_avd
persist_environment
configure_kvm_access

echo "Android environment ready: ANDROID_HOME=$ANDROID_HOME AVD=$AVD_NAME"
