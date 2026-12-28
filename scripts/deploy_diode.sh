#!/bin/bash
# Examples:
# ./scripts/deploy_diode.sh contracts/DriveMember.sol:DriveMember
# ./scripts/deploy_diode.sh contracts/Drive.sol:Drive --constructor-args 0xaf60faa5cd840b724742f1af116168276112d6a6

set -eo pipefail
set -x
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
if expected_rem not in rems:
    sys.exit(f"ABORT: expected remapping {expected_rem!r}, got {rems!r}")
if evm != expected_evm:
    sys.exit(f"ABORT: expected evm_version {expected_evm!r}, got {evm!r}")
'
forge create --broadcast --legacy --evm-version constantinople --optimize --optimizer-runs 200 --rpc-url $RPC --private-key $(cat diode_glmr.key) $*
