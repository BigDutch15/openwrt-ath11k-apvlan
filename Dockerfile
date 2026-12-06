# Build environment for patched OpenWrt mac80211/ath11k kernel modules.
#
# The OpenWrt SDK ships x86-64 host tools only, so the image is always
# linux/amd64 (on Apple silicon it runs under Rosetta or QEMU).
#
# The SDK is pinned by version and SHA-256, so the modules it builds carry the
# same vermagic as the official release kernel and install on stock firmware.

FROM --platform=linux/amd64 debian:bookworm

ARG OPENWRT_VERSION=25.12.6
ARG TARGET=qualcommax
ARG SUBTARGET=ipq807x
ARG SDK_FILE=openwrt-sdk-25.12.6-qualcommax-ipq807x_gcc-14.3.0_musl.Linux-x86_64.tar.zst
ARG SDK_SHA256=4ce05fafa54286032e3e2de80806256965812507b6abdf7c7e7a615bdf5dc94f

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      build-essential ca-certificates curl file flex bison gawk gettext git \
      libelf-dev libncurses-dev libssl-dev python3 python3-setuptools rsync \
      swig unzip wget xz-utils zlib1g-dev zstd \
 && rm -rf /var/lib/apt/lists/*

# OpenWrt's build system should not run as root.
RUN useradd --create-home --shell /bin/bash build
USER build
WORKDIR /home/build

RUN curl -fsSLo sdk.tar.zst \
      "https://downloads.openwrt.org/releases/${OPENWRT_VERSION}/targets/${TARGET}/${SUBTARGET}/${SDK_FILE}" \
 && echo "${SDK_SHA256}  sdk.tar.zst" | sha256sum -c - \
 && mkdir sdk \
 && tar --zstd -xf sdk.tar.zst -C sdk --strip-components=1 \
 && rm sdk.tar.zst

WORKDIR /home/build/sdk

# Only the base feed is needed: it holds package/kernel/mac80211.
RUN ./scripts/feeds update base \
 && ./scripts/feeds install -p base mac80211 \
 && make defconfig \
 && make package/feeds/base/mac80211/download V=s

COPY --chown=build:build build.sh /home/build/build.sh

ENV OPENWRT_VERSION=${OPENWRT_VERSION} TARGET=${TARGET} SUBTARGET=${SUBTARGET}
ENTRYPOINT ["/home/build/build.sh"]
