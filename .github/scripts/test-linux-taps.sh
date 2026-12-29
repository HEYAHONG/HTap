#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd)
HTAP="${REPO_ROOT}/drv/linux/htap.sh"
cd "${REPO_ROOT}"

if [ ! -f "${HTAP}" ]; then
    echo "htap.sh not found: ${HTAP}" >&2
    exit 1
fi

echo "== Prepare TUN device =="
if [ ! -c /dev/net/tun ]; then
    sudo -n modprobe tun >/dev/null 2>&1 || true
fi
if [ ! -c /dev/net/tun ]; then
    sudo -n mkdir -p /dev/net
    sudo -n mknod /dev/net/tun c 10 200 || true
    sudo -n chmod 666 /dev/net/tun
fi
if [ ! -c /dev/net/tun ]; then
    echo "TUN device /dev/net/tun is not available; cannot run TAP tests." >&2
    exit 1
fi

tmp_dir=$(mktemp -d)
trap 'rm -rf "${tmp_dir}"' EXIT

list_taps() {
    ip tuntap list 2>/dev/null | awk -F': ' '$2 ~ /^tap( |$)/ { print $1 }' | LC_ALL=C sort
}

sh -n "${HTAP}"
sh "${HTAP}" help >/dev/null
list_taps > "${tmp_dir}/baseline"
baseline_count=$(wc -l < "${tmp_dir}/baseline")
echo "Existing TAP interfaces: ${baseline_count}"
cat "${tmp_dir}/baseline"

echo "== Test htap.sh auto add / delete =="
sudo -n sh "${HTAP}" add > "${tmp_dir}/add.out"
list_taps > "${tmp_dir}/after-add"
comm -13 "${tmp_dir}/baseline" "${tmp_dir}/after-add" > "${tmp_dir}/new.out"
new_count=$(wc -l < "${tmp_dir}/new.out")
if [ "${new_count}" -ne 1 ]; then
    echo "Expected one new TAP after add, got ${new_count}" >&2
    cat "${tmp_dir}/new.out" >&2
    exit 1
fi
new_tap=$(cat "${tmp_dir}/new.out")
if [[ ! "${new_tap}" =~ ^htap(0|[1-9][0-9]*)$ ]]; then
    echo "New TAP has invalid name: ${new_tap}" >&2
    exit 1
fi
grep -Fq "Added TAP adapter: ${new_tap}" "${tmp_dir}/add.out"
sh "${HTAP}" list > "${tmp_dir}/list.out"
grep -Fq "${new_tap}" "${tmp_dir}/list.out"
index=${new_tap#htap}
sudo -n sh "${HTAP}" del "${index}" > "${tmp_dir}/del.out"
if list_taps | grep -Fxq "${new_tap}"; then
    echo "TAP ${new_tap} was not removed by del ${index}" >&2
    exit 1
fi
list_taps > "${tmp_dir}/restored"
if ! cmp -s "${tmp_dir}/baseline" "${tmp_dir}/restored"; then
    echo "TAP set was not restored after test delete:" >&2
    diff -u "${tmp_dir}/baseline" "${tmp_dir}/restored" >&2 || true
    exit 1
fi
echo "Auto add/delete passed for ${new_tap}"

echo "== Add four TAP interfaces to leave behind =="
for _ in 1 2 3 4; do
    sudo -n sh "${HTAP}" add
done
list_taps > "${tmp_dir}/final"
comm -13 "${tmp_dir}/baseline" "${tmp_dir}/final" > "${tmp_dir}/final-new.out"
final_new_count=$(wc -l < "${tmp_dir}/final-new.out")
final_removed_count=$(comm -23 "${tmp_dir}/baseline" "${tmp_dir}/final" | wc -l)
if [ "${final_new_count}" -ne 4 ] || [ "${final_removed_count}" -ne 0 ]; then
    echo "Expected four new TAP interfaces and no removed baseline interfaces." >&2
    echo "new=${final_new_count} removed=${final_removed_count}" >&2
    diff -u "${tmp_dir}/baseline" "${tmp_dir}/final" >&2 || true
    exit 1
fi
echo "Final new TAP interfaces:"
cat "${tmp_dir}/final-new.out"
echo "PASS: htap.sh add/delete tested; four new TAP interfaces are left in place."
