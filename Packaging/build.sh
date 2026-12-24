#!/usr/bin/env zsh
set -euo pipefail

# Builds the universal calc binary and zips it with info.plist and assets into an .alfredworkflow.
ROOT="${0:A:h:h}"
cd "${ROOT}"
FINAL="${ROOT}/Packaging/dist"
SIGN_ID="${SIGN_IDENTITY:--}"

# Everything is built in a temporary folder that replaces dist only on success.
WORK="$(mktemp -d "${ROOT}/Packaging/dist.tmp.XXXXXX")"
cleanup() {
  [[ ! -d "${WORK}/old" || -e "${FINAL}" ]] || mv "${WORK}/old" "${FINAL}"
  rm -rf "${WORK}"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
DIST="${WORK}/dist"
STAGE="${DIST}/stage"
OUT="${DIST}/CalculateAnything.alfredworkflow"
mkdir -p "${STAGE}"

swift build -c release --arch arm64 --arch x86_64 --scratch-path "${ROOT}/.build-pkg"
BIN="$(swift build -c release --arch arm64 --arch x86_64 --scratch-path "${ROOT}/.build-pkg" --show-bin-path)/calc"

# Fail unless both architectures are present.
INFO="$(lipo -info "${BIN}")"
print -r -- "${INFO}"
[[ "${INFO}" == *arm64* && "${INFO}" == *x86_64* ]] || { print -u2 "binary is not universal"; exit 1; }

cp "${BIN}" "${STAGE}/calc"
# Symbols are removed before signing, which stripping would otherwise invalidate.
strip "${STAGE}/calc"
cp "${ROOT}/info.plist" "${STAGE}/info.plist"
cp "${ROOT}/icon.png" "${STAGE}/icon.png"

# Per-object icons named after the object UID.
for png in "${ROOT}"/[0-9A-F]*-*-*-*-*.png(N); do cp "${png}" "${STAGE}/"; done

if [[ "${SIGN_ID}" == "-" ]]; then
  codesign -s - --force "${STAGE}/calc"
else
  codesign -s "${SIGN_ID}" --force --options runtime --timestamp "${STAGE}/calc"
fi
codesign -dv "${STAGE}/calc" 2>&1 | grep -E 'Signature|Identifier' || true

BIN_SIZE="$(stat -f %z "${STAGE}/calc")"
(cd "${STAGE}" && zip -qry "${OUT}" .)
rm -rf "${STAGE}"

# Optional notarization (Developer ID builds only); needs a notarytool keychain profile.
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  [[ "${SIGN_ID}" != "-" ]] || { print -u2 "NOTARY_PROFILE requires a Developer ID SIGN_IDENTITY"; exit 1; }
  # the workflow is already a zip; notarytool only needs a .zip name, so submit a byte-for-byte copy
  NOTARY_ZIP="${DIST}/notary-submit.zip"
  cp "${OUT}" "${NOTARY_ZIP}"
  NOTARY_LOG="$(xcrun notarytool submit "${NOTARY_ZIP}" --keychain-profile "${NOTARY_PROFILE}" --wait)"
  print -r -- "${NOTARY_LOG}"
  [[ "${NOTARY_LOG}" == *"status: Accepted"* ]] || { print -u2 "notarization was not accepted"; exit 1; }
  rm -f "${NOTARY_ZIP}"
  # stapler cannot attach a ticket to a bare binary or zip, so Gatekeeper checks the ticket online.
fi
# Read before publishing, so a failure keeps the previous package.
ZIP_SIZE="$(stat -f %z "${OUT}")"
CHECKSUM="$(shasum -a 256 "${OUT}")"
# A single rename replaces the previous archive.
mkdir -p "${FINAL}"
[[ ! -d "${FINAL}/CalculateAnything.alfredworkflow" ]] || { print -u2 "a folder is in the way of the archive"; exit 1; }
mv -f "${OUT}" "${FINAL}/CalculateAnything.alfredworkflow"
OUT="${FINAL}/CalculateAnything.alfredworkflow"
print "size: ${BIN_SIZE} bytes stripped binary, ${ZIP_SIZE} bytes zip"
print "sha256: ${CHECKSUM%% *}  ${OUT}"
