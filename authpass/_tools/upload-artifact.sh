#!/usr/bin/env bash

set -xeu -o pipefail

function _trap_exit {
    rc=$1
    lineno=$2
    command=$3
    if (( $rc )) ; then
        echo "Exiting with error ($rc) at line $lineno: $command"
    fi
    exit $rc
}

trap '_trap_exit $? $LINENO "$BASH_COMMAND"' EXIT

root="${0%/*}/.."

upload_file="$1"
# The name it is published under, when that is not the name on disk. snapcraft
# writes a file whose name says nothing about the version, and the download
# page is generated from these names.
remote_name="${2:-$( basename "${upload_file}" )}"

test -f "$upload_file"

set +x
set -v

# Checked *after* `set +x`, and without expanding the value. Under xtrace bash
# prints a command after expansion, so `: "${ARTIFACT_TOKEN:?...}"` above this
# line printed the token itself into the log — and these logs are public. That
# is how the token rotated this morning was public again by lunchtime. `:+set`
# expands to the word "set" or to nothing, never to the secret.
if [ -z "${ARTIFACT_TOKEN:+set}" ]; then
  echo "ARTIFACT_TOKEN is not set — run this under 'cux_ship secrets exec'" >&2
  exit 1
fi

token="${ARTIFACT_TOKEN}"

# A runner occasionally cannot reach the server, or loses it mid-upload. curl's
# own idea of a transient error leaves out the second, so retry everything.
# A refusal then takes half a minute longer to fail. Repeating an upload is
# safe: the server accepts the same file again.
retry_options=(--connect-timeout 30 --retry 5 --retry-all-errors)

# `| cat` is for the progress bar: curl hides it while the response goes to a
# terminal. `pipefail` above keeps a refused upload from ending in `cat`'s zero.
curl --request POST \
    --url https://data.authpass.app/data/artifact.push \
    --fail \
    "${retry_options[@]}" \
    --progress-bar \
    --form token="${token}" \
    --form upload="@${upload_file}" \
    --form filename="${remote_name}" | cat

# The build manifest travels beside its artifact, across this hop like every
# other: a repackager (make_deb) downloads it next to the tarball, verifies
# the bytes against its digest, and derives its own manifest from it. Absent
# for artifacts nothing writes one for yet, so its absence is not an error —
# but the two uploads are not atomic, so a `latest` alias can briefly name a
# tarball whose sidecar is one PUT behind; the consumer's digest check turns
# that skew into a loud retry rather than silent wrongness.
# A refusal is not tolerated: artifact-push.php derives the `.manifest.json`
# companion from the artifact allow-list itself rather than keeping a second
# list of its own, so every filename it admits brings its sidecar with it. A
# refusal means something is actually wrong, and leaving half a pair on the
# server is the state the digest check downstream exists to make loud.
manifest_file="${upload_file}.manifest.json"
if [ -f "${manifest_file}" ]; then
  curl --request POST \
      --url https://data.authpass.app/data/artifact.push \
      --fail \
      "${retry_options[@]}" \
      --form token="${token}" \
      --form upload="@${manifest_file}" \
      --form filename="${remote_name}.manifest.json"
fi

