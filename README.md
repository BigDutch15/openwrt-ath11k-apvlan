# openwrt-ath11k-apvlan

Dynamic VLANs (AP/VLAN interfaces) for **ath11k** Wi-Fi on stock OpenWrt,
without reflashing.

Stock ath11k only offers `managed`, `AP`, `monitor` and `mesh point`
interface modes. Without `AP/VLAN`, hostapd can't put individual clients on
different VLANs, so these don't work on IPQ807x devices (Linksys MX4200/MX4300,
Xiaomi AX3600, Dynalink DL-WRX36 and others):

- per-passphrase VLANs (`wpa_psk_file` with `vlanid=`, OpenWrt `wifi-station` / `wifi-vlan`)
- per-MAC VLANs
- RADIUS-assigned VLANs (`dynamic_vlan`)

This repo builds the official OpenWrt `mac80211` package with one extra
patch and gives you drop-in replacement kernel modules for a stock OpenWrt
release.

## The patch

[`patches/990-ath11k-add-support-for-dynamic-vlan.patch`](patches/990-ath11k-add-support-for-dynamic-vlan.patch)
is **[PATCH v3] ath11k: add support for dynamic vlan (ap/vlan)** by David Rapaň,
co-developed by Seevalamuthu Mariappan, posted to the ath11k list on
2025-05-22 ([archive](http://lists.infradead.org/pipermail/ath11k/2025-May/007434.html)).
It is **not merged upstream**. It:

- advertises `AP_VLAN` in ath11k's interface modes;
- encrypts per-VLAN group (multicast/broadcast) traffic in software and adds
  HTT metadata so the firmware sends it unmodified;
- sends AP/VLAN unicast frames through mac80211's 802.3 (encap offload) path,
  which is why `net/mac80211/tx.c` is patched too.

The upstream author tested it on IPQ8074 with firmware `WLAN.HK.2.9.0.1`.

## Build

Needs Docker (any engine that can run `linux/amd64`; Apple silicon works via
Rosetta). The OpenWrt SDK is downloaded inside the image and checked against
its published SHA-256.

```bash
docker build -t openwrt-ath11k-apvlan:25.12.6 .
mkdir -p out   # on Linux also: sudo chown 1000:1000 out
docker run --rm \
  -v apvlan-sdk-25.12.6:/home/build/sdk \
  -v "$PWD/patches:/patches:ro" -v "$PWD/out:/out" \
  openwrt-ath11k-apvlan:25.12.6
```

`out/` then holds `kmod-cfg80211`, `kmod-mac80211`, `kmod-ath`, `kmod-ath11k`,
`kmod-ath11k-ahb` and `kmod-qcom-qmi-helpers` `.apk` files, `SHA256SUMS`
and `build.log`.

The named volume keeps the SDK's build state, so a second run (for example
after changing the patch) only rebuilds the Wi-Fi driver. Use a new volume
name per release. Don't replace it with a bind mount from a case-insensitive
filesystem (default macOS APFS): the kernel tree has files whose names differ
only by case.

`build.sh` turns off the SDK's "build everything" defaults (`CONFIG_ALL`,
`CONFIG_ALL_NONSHARED`, `CONFIG_ALL_KMODS`), which otherwise make it build
every hostapd/wpad variant and their TLS libraries first. It builds with all
CPUs and retries with one job if the parallel build fails. Set `-e JOBS=n` to
choose the job count.

### Other releases or targets

The defaults are OpenWrt **25.12.6**, `qualcommax/ipq807x`. For another
release or target, pass build args (take the file name and hash from that
release's `sha256sums`):

```bash
docker build \
  --build-arg OPENWRT_VERSION=25.12.7 \
  --build-arg TARGET=qualcommax --build-arg SUBTARGET=ipq807x \
  --build-arg SDK_FILE=openwrt-sdk-25.12.7-qualcommax-ipq807x_gcc-14.3.0_musl.Linux-x86_64.tar.zst \
  --build-arg SDK_SHA256=<sha256> \
  -t openwrt-ath11k-apvlan:25.12.7 .
```

The modules only load on the exact release (kernel vermagic) they were built
for.

## Install

First save the stock packages on the device, so you can roll back without
internet access:

```sh
apk update
mkdir -p /root/stock-kmods && cd /root/stock-kmods
apk fetch kmod-cfg80211 kmod-mac80211 kmod-ath kmod-ath11k kmod-ath11k-ahb kmod-qcom-qmi-helpers
```

Then copy the six `.apk` files from `out/` to `/tmp/apvlan` on the device and
install them over the stock ones (same version, so apk reports "Replacing"):

```sh
cd /tmp/apvlan
apk add --simulate --allow-untrusted ./kmod-*.apk   # should replace exactly six packages
apk add --allow-untrusted ./kmod-*.apk
reboot
```

`--allow-untrusted` is needed because the packages are signed with the SDK's
local key, not the OpenWrt release key. After the reboot, `iw list` should
show `AP/VLAN` under "Supported interface modes".

## Rollback

```sh
cd /root/stock-kmods && apk add --allow-untrusted ./kmod-*.apk && reboot
```

## Tested

On a Linksys MX4200 v1 running OpenWrt 25.12.6 (firmware
`WLAN.HK.2.9.0.1-02146`):

- the patch applies to OpenWrt's ath11k with offsets and one fuzzy hunk in
  `net/mac80211/tx.c`, no failures;
- after installing, only `ath11k.ko` and `mac80211.ko` differ from stock (the
  other four modules are byte-identical, as expected from a reproducible
  build); both radios list `AP/VLAN` and the firmware loads normally;
- not yet tested: clients on per-passphrase VLANs, and multicast/broadcast
  on those VLANs.

## Full OpenWrt builds

If you build complete OpenWrt images instead, the same patch is on the
[`ath11k-apvlan-25.12.6`](https://github.com/BigDutch15/openwrt/tree/ath11k-apvlan-25.12.6)
branch of a fork of `openwrt/openwrt`, at
`package/kernel/mac80211/patches/ath11k/`, one commit on top of the OpenWrt
v25.12.6 release commit (`64900e7`).

## Caveats

- Installing local packages pins them by hash in `/etc/apk/world`, so a
  plain `apk upgrade` should leave them alone. A firmware upgrade (`owut`,
  sysupgrade) brings back the stock modules: rebuild for each new release.
- The patch changes how group traffic is encrypted. Test multicast and
  broadcast (DHCP, mDNS, SSDP) on every VLAN before relying on it.
- Unmerged, lightly reviewed kernel code. Use at your own risk.

## License

GPL-2.0, like the Linux code the patch modifies. See [LICENSE](LICENSE).
