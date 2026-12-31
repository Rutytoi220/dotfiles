#!/usr/bin/env bash
#
# Mount the samba shares from the NAS.
#
#   sudo ~/.config/hypr/scripts/mount-shares.sh
#
#   //$NAS_HOST/NAS        ->  /mnt/nas        (the whole share)
#   //$NAS_HOST/NAS/notes  ->  ~/notes         (a folder inside the share)
#
# "notes" is not a share of its own, it is a directory inside the NAS share.
# The kernel's prefixpath option is accepted but the server ignores it, which
# would put the whole share on ~/notes - so ~/notes is a symlink into the NAS
# mount instead, which is exact and needs no kernel support.
#
# The credentials come from ~/.config/smb-credentials:
#
#     user=YOURNAME
#     password=YOURPASSWORD
#
# uid/gid are added by this script.  That matters: when a credentials file is
# used, mount.cifs ignores uid= and gid= on the command line, so without them
# the mount falls back to uid=0 with forceuid and every file looks root owned
# (and therefore read only for you).
#
set -uo pipefail

# sudo resets $HOME to /root, so the *real* user's home has to be resolved
REAL_USER="${SUDO_USER:-$(id -un)}"
REAL_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6)"
[[ -f "$REAL_HOME/.config/shell/local.env" ]] && source "$REAL_HOME/.config/shell/local.env"
SERVER="${NAS_HOST:?Set NAS_HOST in $REAL_HOME/.config/shell/local.env}"
CRED="$REAL_HOME/.config/smb-credentials"
NAS_MOUNT="/mnt/nas"
NOTES_DIR="$REAL_HOME/notes"
MY_UID=$(id -u)
MY_GID=$(id -g)

if [[ ! -f "$CRED" ]]; then
    echo "no credentials file - create $CRED with:" >&2
    echo "    user=YOURNAME" >&2
    echo "    password=YOURPASSWORD" >&2
    exit 1
fi
chmod 600 "$CRED"

if ! command -v mount.cifs >/dev/null; then
    echo "mount.cifs is missing - sudo pacman -S cifs-utils" >&2
    exit 1
fi

# --- build a credentials file that also carries uid/gid ---------------------
WORKCRED=$(mktemp /tmp/mount-shares.XXXXXX)
chmod 600 "$WORKCRED"
{
    grep -vE '^[[:space:]]*(uid|gid|forceuid|forcegid)=' "$CRED" | grep -vE '^[[:space:]]*$'
    echo "uid=$MY_UID"
    echo "gid=$MY_GID"
} > "$WORKCRED"
trap 'rm -f "$WORKCRED"' EXIT

rc=0

# --- the NAS share itself ---------------------------------------------------
mkdir -p "$NAS_MOUNT"
if mountpoint -q "$NAS_MOUNT"; then
    # always remount: the old one may have the wrong uid
    umount "$NAS_MOUNT" 2>/dev/null || umount -l "$NAS_MOUNT" 2>/dev/null || true
fi

if mount -t cifs "//$SERVER/NAS" "$NAS_MOUNT" \
    -o "vers=3.0,credentials=$WORKCRED,rw,iocharset=utf8,nosuid,nodev,noexec,cache=none,actimeo=1" 2>/tmp/mount-shares.err; then
    echo "mounted //$SERVER/NAS -> $NAS_MOUNT (uid=$MY_UID)"
elif mount -t cifs "//$SERVER/NAS" "$NAS_MOUNT" \
    -o "guest,vers=3.0,uid=$MY_UID,gid=$MY_GID,rw,iocharset=utf8" 2>/dev/null; then
    echo "mounted //$SERVER/NAS -> $NAS_MOUNT (guest, uid=$MY_UID)"
else
    echo "could not mount //$SERVER/NAS -> $NAS_MOUNT:" >&2
    sed 's/^/    /' /tmp/mount-shares.err >&2
    exit 1
fi

# --- the notes directory ----------------------------------------------------
if mountpoint -q "$NOTES_DIR"; then
    umount "$NOTES_DIR" 2>/dev/null || umount -l "$NOTES_DIR" 2>/dev/null || true
fi

if [[ -d "$NOTES_DIR" && ! -L "$NOTES_DIR" ]]; then
    if [[ -z "$(ls -A "$NOTES_DIR" 2>/dev/null)" ]]; then
        rmdir "$NOTES_DIR" 2>/dev/null || true
    else
        echo "    $NOTES_DIR is a non-empty directory - not touching it" >&2
        rc=1
    fi
fi

if [[ ! -e "$NOTES_DIR" ]]; then
    ln -s "$NAS_MOUNT/notes" "$NOTES_DIR"
    echo "linked $NOTES_DIR -> $NAS_MOUNT/notes"
fi

exit $rc
