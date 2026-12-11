#!/bin/bash
set -euo pipefail
platform=macos
script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
source "$script_dir/unix-common.sh"
main "$@"
