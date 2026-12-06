#!/bin/bash
# Runs inside the container. Adds patches/*.patch to OpenWrt's mac80211
# package, builds it, and copies the resulting kmod .apk files to /out.
#
# Mount a named volume at /home/build/sdk to keep build state between runs:
# the first run fills it from the image, later runs only rebuild mac80211.
set -euo pipefail

mkdir -p /out
# On Linux, Docker creates a missing bind-mount folder owned by root, and the
# build user (uid 1000) can't write to it. Fail now, not after the build.
if ! touch /out/.write-test 2>/dev/null; then
  echo "/out is not writable by uid $(id -u). Create it before running, owned by uid 1000:" >&2
  echo "  mkdir -p out && sudo chown 1000:1000 out" >&2
  exit 1
fi
rm -f /out/.write-test
exec > >(tee /out/build.log) 2>&1

PKG_DIR=$(readlink -f package/feeds/base/mac80211)
PATCH_DIR="$PKG_DIR/patches/ath11k"

shopt -s nullglob
patches=(/patches/*.patch)
if [ ${#patches[@]} -eq 0 ]; then
  echo "no patches found in /patches" >&2
  exit 1
fi
for p in "${patches[@]}"; do
  echo ">> adding $(basename "$p")"
  cp "$p" "$PATCH_DIR/"
done

# The SDK ships with the buildbot's "build everything" settings (CONFIG_ALL,
# CONFIG_ALL_NONSHARED, CONFIG_ALL_KMODS and every hostapd/wpad variant as a
# module), which turns a driver build into hours of unrelated packages.
# Drop every optional package and select only what we need.
sed -i -e '/^CONFIG_ALL=/d' -e '/^CONFIG_ALL_NONSHARED=/d' -e '/^CONFIG_ALL_KMODS=/d' \
       -e '/^CONFIG_PACKAGE_.*=m$/d' .config
cat >> .config <<'EOF'
# CONFIG_ALL is not set
# CONFIG_ALL_NONSHARED is not set
# CONFIG_ALL_KMODS is not set
CONFIG_PACKAGE_kmod-cfg80211=m
CONFIG_PACKAGE_kmod-mac80211=m
CONFIG_PACKAGE_kmod-ath=m
CONFIG_PACKAGE_kmod-ath11k=m
CONFIG_PACKAGE_kmod-ath11k-ahb=m
CONFIG_PACKAGE_kmod-qcom-qmi-helpers=m
EOF
make defconfig >/dev/null
echo ">> enabled packages:"; grep -E '^CONFIG_PACKAGE_.*=m$' .config

make package/feeds/base/mac80211/clean

# Parallel builds can fail with "write jobserver: Bad file descriptor" in a
# dependency (seen in lua). Anything already built is kept, so retry with one
# job if the parallel run fails.
JOBS=${JOBS:-$(nproc)}
if ! make -j"$JOBS" package/feeds/base/mac80211/compile V=s; then
  echo ">> parallel build failed, retrying with one job"
  make -j1 package/feeds/base/mac80211/compile V=s
fi

# Exactly the six packages the AP needs; "-[0-9]" keeps kmod-ath11k-pci and
# kmod-mac80211-hwsim out. A missing package fails the run (set -e).
for pkg in cfg80211 mac80211 ath ath11k ath11k-ahb qcom-qmi-helpers; do
  cp -v bin/targets/*/*/packages/kmod-"$pkg"-[0-9]*.apk /out/
done
( cd /out && sha256sum ./*.apk > SHA256SUMS && cat SHA256SUMS )
