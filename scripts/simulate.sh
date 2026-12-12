#!/usr/bin/env bash
# Runs one simulated Force Click drag in a debug build and prints the result.
#   scripts/simulate.sh X Y DX DY [resize]
set -euo pipefail
[[ $# -ge 4 ]] || { echo "uso: $0 X Y DX DY [resize]" >&2; exit 1; }

spec="$1,$2,$3,$4${5:+,$5}"
swift -e "import Foundation; DistributedNotificationCenter.default().postNotificationName(.init(\"dev.franelfers.ClickNMove.simulate\"), object: \"$spec\", userInfo: nil, deliverImmediately: true)"
sleep 2
/usr/bin/log show --last 4s --info --predicate 'subsystem == "dev.franelfers.ClickNMove" AND category == "sim"' \
    | sed -n 's/.*\[dev.franelfers.ClickNMove:sim\] //p' | grep -v "SIM other"
