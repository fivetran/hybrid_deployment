#!/bin/bash
# Packages the agent chart and fails if the package holds a file that is not in
# scripts/chart-allowlist.txt.
#
# agent/.helmignore ignores everything, so running helm on agent/ by hand fails.
# This script packages a copy of agent/ whose .helmignore only skips values.*.yaml.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
chart_dir="$repo_root/agent"
allowlist="$repo_root/scripts/chart-allowlist.txt"
out_dir=${1:-"$repo_root/dist"}

if [[ "$(grep -v -e '^#' -e '^[[:space:]]*$' "$chart_dir/.helmignore")" != "*" ]]; then
    echo "agent/.helmignore must hold only '*' and comments, so that agent/ can't be packaged by hand." >&2
    exit 1
fi

patterns=()
while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    patterns+=("$line")
done < "$allowlist"
if (( ${#patterns[@]} == 0 )); then
    echo "scripts/chart-allowlist.txt is missing or lists no files." >&2
    exit 1
fi

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
cp -R "$chart_dir" "$work_dir/agent"
printf 'values.*.yaml\n' > "$work_dir/agent/.helmignore"

mkdir -p "$out_dir"
package=$(helm package "$work_dir/agent" --destination "$out_dir" | sed -n 's/^Successfully packaged chart and saved it to: //p')
if [[ -z "$package" ]]; then
    echo "helm package did not report where it saved the chart." >&2
    exit 1
fi

if ! entries=$(tar -tzf "$package"); then
    rm -f "$package"
    echo "Could not list the files in $package." >&2
    exit 1
fi

extra=()
while IFS= read -r entry; do
    file=${entry#*/}
    allowed=false
    for pattern in "${patterns[@]}"; do
        # shellcheck disable=SC2053 # the pattern is a glob on purpose
        if [[ "$file" == $pattern ]]; then
            allowed=true
            break
        fi
    done
    "$allowed" || extra+=("$file")
done <<< "$entries"

if (( ${#extra[@]} > 0 )); then
    rm -f "$package"
    echo "The chart package contains files that are not in scripts/chart-allowlist.txt:" >&2
    printf '  %s\n' "${extra[@]}" >&2
    echo "Remove them from agent/, or add them to the allowlist if they belong in the chart." >&2
    exit 1
fi

echo "$package"
