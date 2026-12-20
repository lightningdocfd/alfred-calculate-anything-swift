#!/usr/bin/env zsh
set -euo pipefail
# Runs calc on every golden query; compares title, valid and arg per item with the upstream recording.
# Exits 1 on any DIFF whose query and output are not listed together in Tests/golden/approved_diffs.txt, or on an approved entry that no longer matches.
cd "${0:A:h}/../.."
# CALC_BIN picks an already built binary (CI passes the release build); otherwise the debug build is used
if [[ -n "${CALC_BIN:-}" ]]; then
  BIN="${CALC_BIN}"
  [[ -x "${BIN}" ]] || { print -u2 "CALC_BIN is not an executable: ${BIN}"; exit 2; }
else
  swift build >&2
  BIN="$(swift build --show-bin-path)/calc"
fi
export alfred_workflow_data="${PWD}/.data/swift"
APPROVED="Tests/golden/approved_diffs.txt"
sig='.items|map("\(.title)\t\(if .valid == null then true else .valid end)\t\(.arg // "")")|join(" | ")'
bad=0; seen=()
while IFS= read -r line; do
  action="$(jq -r .action <<<"${line}")"; query="$(jq -r .query <<<"${line}")"
  [[ "${action}" == "color" ]] && continue
  up="$(jq -r ".output|fromjson|${sig}" <<<"${line}")"
  q="${query}"; [[ "${action}" == "vat" && "${query}" != *vat* ]] && q="vat ${query}"
  sw="$("${BIN}" "${q}" | jq -r "${sig}")"
  if [[ "${up}" == "${sw}" ]]; then st=SAME
  elif grep -qxF -- "${query}"$'\t'"${sw}" "${APPROVED}"; then st=APPROVED; seen+=("${query}"$'\t'"${sw}")
  else st=DIFF; bad=1; fi
  printf '%s\t%s\t%s\t%s\n' "${st}" "${query}" "${up}" "${sw}"
done < Tests/golden/expected_upstream.jsonl
while IFS= read -r a; do
  [[ -z "${a}" || "${a}" == \#* ]] && continue
  (( ${seen[(Ie)${a}]} )) || { print -u2 "STALE approval (no longer differs, or output changed): ${a}"; bad=1; }
done < "${APPROVED}"
exit ${bad}
