#!/bin/sh
# Usage: start.sh <cell>
set -eu
exec "$(dirname "$0")/scale.sh" "${1:?cell name}" all 2
