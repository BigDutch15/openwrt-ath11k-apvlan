# Task: build the patched ath11k kernel modules

You are working in `/root/openwrt-ath11k-apvlan` on a Debian 13 machine with
Docker. Read `README.md`, `Dockerfile` and `build.sh` first.

## Goal

Build the OpenWrt 25.12.6 `qualcommax/ipq807x` kernel modules with
`patches/990-ath11k-add-support-for-dynamic-vlan.patch` applied, and write a
report.

## Rules

- Work only inside `/root/openwrt-ath11k-apvlan` and Docker. Don't install
  packages on this machine, don't use `ssh`, and don't contact any address on
  the local network other than the Ollama server you are already using.
- **Don't edit the patch, `Dockerfile` or `build.sh`.** If something fails,
  stop and describe the failure in `REPORT.md` instead of changing code.
- The build takes a long time (30-90 minutes). Never run it in the
  foreground. Start it in the background and check the log every few minutes.

## Steps

1. Build the image:

   ```sh
   docker build -t openwrt-ath11k-apvlan:25.12.6 . > out-image.log 2>&1
   ```

   It must end without `ERROR`, and the log must contain `sdk.tar.zst: OK`.

2. Start the module build in the background:

   ```sh
   mkdir -p out && chown 1000:1000 out
   docker volume create apvlan-sdk-25.12.6
   nohup docker run --rm --name apvlan-build \
     -v apvlan-sdk-25.12.6:/home/build/sdk \
     -v "$PWD/patches:/patches:ro" -v "$PWD/out:/out" \
     openwrt-ath11k-apvlan:25.12.6 > out-run.log 2>&1 &
   ```

3. Wait for it. Every 3-5 minutes run:

   ```sh
   docker ps --filter name=apvlan-build --format '{{.Status}}'
   grep '^time: ' out/build.log | tail -3
   tail -3 out/build.log
   ```

   It is finished when `docker ps` prints nothing.

4. Check the result. All of these must be true:

   - `out/` contains exactly these six files, each a `.apk`, plus
     `SHA256SUMS` and `build.log`:
     `kmod-cfg80211`, `kmod-mac80211`, `kmod-ath`, `kmod-ath11k`,
     `kmod-ath11k-ahb`, `kmod-qcom-qmi-helpers`
     (each named `<package>-6.12.112.6.18.55-r2.apk`).
   - The patch applied: `grep -n '990-ath11k' out/build.log` shows it being
     applied, and `grep -n -E 'Hunk #[0-9]+ FAILED|\.rej' out/build.log`
     prints nothing.
   - The driver really has the change. The SDK deletes the driver source
     after packaging, so check the unstripped module it keeps instead:

     ```sh
     docker run --rm --entrypoint sh -v apvlan-sdk-25.12.6:/home/build/sdk \
       openwrt-ath11k-apvlan:25.12.6 -c \
       'grep -c htt_metadata /home/build/sdk/build_dir/target-*/linux-*/mac80211-regular/backports-6.18.55/.pkgdir/kmod-ath11k/lib/modules/*/ath11k.ko'
     ```

     It must print a number greater than 0 (the stock module has none).

5. Write `REPORT.md` with:
   - whether each check in step 4 passed (copy the command output);
   - the contents of `out/SHA256SUMS`;
   - how long the image build and the module build took;
   - any warnings or errors you saw, quoted exactly.

You are done when `REPORT.md` exists. Don't install the modules anywhere.
