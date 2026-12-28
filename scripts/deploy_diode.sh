#!/bin/bash
# Examples:
# ./scripts/deploy_diode.sh contracts/DriveMember.sol:DriveMember
# ./scripts/deploy_diode.sh contracts/Drive.sol:Drive --constructor-args 0xaf60faa5cd840b724742f1af116168276112d6a6

set -eo pipefail
set -x
for arg in "$@"; do
  case "$arg" in
    -R|-R*|--remappings|--remappings=*|--remappings-env|--remappings-env=*|--evm-version|--evm-version=*|--config-path|--config-path=*)
      echo "ABORT: forbidden override flag $arg" >&2
      exit 1
      ;;
  esac
done
export RPC=https://eu2.prenet.diode.io:8443
# export RPC=http://localhost:3834
export FOUNDRY_PROFILE=diode
forge config --json | python3 -c '
import json, sys
cfg = json.load(sys.stdin)
rems = cfg.get("remappings", [])
evm = cfg.get("evm_version")
expected_rem = "cross/=lib/diode/"
expected_evm = "constantinople"
cross_rems = [r for r in rems if r.startswith("cross") or ":cross" in r.split("=", 1)[0]]
if cross_rems != [expected_rem]:
    sys.exit(f"ABORT: expected exact single remapping {expected_rem!r}, got cross_remaps={cross_rems!r} (all={rems!r})")
if evm != expected_evm:
    sys.exit(f"ABORT: expected evm_version {expected_evm!r}, got {evm!r}")
'
forge create --broadcast --legacy --evm-version constantinople --optimize --optimizer-runs 200 --rpc-url $RPC --private-key $(cat diode_glmr.key) $*
