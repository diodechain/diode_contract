#!/bin/bash
set -xe 
# Examples:
# ./scripts/deploy_oasis.sh contracts/Proxy8.sol:Proxy8 --constructor-args <target> 0xDA92764BB12E91010D132BcDd8e4a0270EE25fc9 # Owner=Foundation
# ./scripts/deploy_oasis.sh contracts/Proxy8.sol:Proxy8 --constructor-args <target> 0x7102533B13b950c964efd346Ee15041E3e55413f # Owner=Deployment Wallet 
# ./scripts/deploy_oasis.sh contracts/MultiSigWallet.sol:MultiSigWallet --constructor-args ["0xA81c1450dd147cf99238072469C50d3b1b1f2C73","0xa432BaD7a40Be97875d5cba7822bBe47E6A5E1Dd","0x81dd8aFf2BcCc1002c4289C5bcBeF4110241A8E1","0x5420D71f9f78E6B50D555B6428BF3E154935880e","0x7102533B13b950c964efd346Ee15041E3e55413f"], 1
# ./scripts/deploy_oasis.sh contracts/DriveInvites.sol:DriveInvites --constructor-args 0x355DdBCf0e9fD70D78829eEcb443389290Ee53E1
# ./scripts/deploy_oasis.sh --use 0.7.6 contracts/DriveFactory.sol:DriveFactory
# ./scripts/deploy_oasis.sh --use 0.7.6 contracts/BNS.sol:BNS

# ./scripts/deploy_oasis.sh --use 0.7.6 contracts/Drive.sol:Drive --constructor-args 0x6cbf10355F8a16F7cd2F7aa762c08374959cE1bD
# ./scripts/deploy_oasis.sh --use 0.7.6 contracts/DriveMember.sol:DriveMember

# New Deployment for individual deployments of proxy contracts
# ./scripts/deploy_oasis.sh contracts/ZTNAOrganisation.sol:ZTNAOrganisation --constructor-args 0xf90314E31D34C7ad82382f1a9dCB5Fc0FDA71ACe
# ./scripts/deploy_oasis.sh contracts/ZTNAPerimeterContract.sol:ZTNAPerimeterContract
# ./scripts/deploy_oasis.sh contracts/ZTNAWallet.sol:ZTNAWallet
# ./scripts/deploy_oasis.sh contracts/ZTNAPerimeterRegistry.sol:ZTNAPerimeterRegistry




# Parse arguments to check if --use flag is already provided
has_use_flag=false
for arg in "$@"; do
  if [[ "$arg" == "--use" ]]; then
    has_use_flag=true
    break
  fi
done

# If --use flag is not provided, append the default version
if [ "$has_use_flag" = false ]; then
  ARGS="--use 0.8.24 $*"
else
  ARGS="$*"
fi


export RPC=https://sapphire.oasis.io
export RPC=https://oasis-sapphire-mainnet.core.chainstack.com/d0b6f5fedb063c7002c88a6fbb0e2b31
# export RPC=https://testnet.sapphire.oasis.io
export FOUNDRY_PROFILE=oasis
export ETH_GAS_LIMIT=10000000
set -xeo pipefail
for arg in "$@"; do
  case "$arg" in
    -R|-R*|--remappings|--remappings=*|--remappings-env|--remappings-env=*|--evm-version|--evm-version=*|--config-path|--config-path=*)
      echo "ABORT: forbidden override flag $arg" >&2
      exit 1
      ;;
  esac
done
forge config --json | python3 -c '
import json, sys
cfg = json.load(sys.stdin)
rems = cfg.get("remappings", [])
evm = cfg.get("evm_version")
expected_rem = "cross/=lib/oasis/"
expected_evm = "paris"
cross_rems = [r for r in rems if r.startswith("cross") or ":cross" in r.split("=", 1)[0]]
if cross_rems != [expected_rem]:
    sys.exit(f"ABORT: expected exact single remapping {expected_rem!r}, got cross_remaps={cross_rems!r} (all={rems!r})")
if evm != expected_evm:
    sys.exit(f"ABORT: expected evm_version {expected_evm!r}, got {evm!r}")
'
# forge compile --evm-version paris --optimize --optimizer-runs 200 --sizes contracts/ZTNAPerimeterRegistry.sol
forge create --broadcast --legacy --evm-version paris --optimize --optimizer-runs 200 --rpc-url $RPC --private-key $(cat diode_glmr.key) --verify --verifier sourcify $ARGS
