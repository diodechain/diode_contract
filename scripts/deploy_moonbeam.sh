#!/bin/bash

# Examples:
# ./scripts/deploy_moonbeam.sh contracts/BNS.sol:BNS
# ./scripts/deploy_moonbeam.sh contracts/DiodeToken.sol:DiodeToken --constructor-args 0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704 0xA32a9eD71fBF22e6D197c13725Ad61958e9a4499 false
# ./scripts/deploy_moonbeam.sh contracts/DiodeRegistryLight.sol:DiodeRegistryLight --constructor-args 0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704 0x434116a99619f2B465A137199C38c1Aab0353913
# ./scripts/deploy_moonbeam.sh contracts/Proxy8.sol:Proxy8 --constructor-args 0x75637505b914eC9C6e9B8eDe383605cD117b0C99 0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704
# ./scripts/deploy_moonbeam.sh contracts/DevFleetContract.sol:DevFleetContract --constructor-args 0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704
# ./scripts/deploy_moonbeam.sh contracts/DriveMember.sol:DriveMember
# ./scripts/deploy_moonbeam.sh contracts/Drive.sol:Drive --constructor-args 0x8a093e3A83F63A00FFFC4729aa55482845a49294
# ./scripts/deploy_moonbeam.sh contracts/FleetContractUpgradeable.sol:FleetContractUpgradeable --constructor-args 0xD78653669fd3df4dF8F3141Ffa53462121d117a4
# ./scripts/deploy_moonbeam.sh contracts/Bridge.sol:Bridge --constructor-args 0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704 [] 3
# ./scripts/deploy_moonbeam.sh contracts/DiodeNodeRegistry.sol:DiodeNodeRegistry --constructor-args 0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704 0x434116a99619f2B465A137199C38c1Aab0353913

# ./scripts/deploy_moonbeam.sh contracts/UpgradeLedger.sol:UpgradeLedger --constructor-args 0x7102533B13b950c964efd346Ee15041E3e55413f 0x434116a99619f2B465A137199C38c1Aab0353913
# ./scripts/deploy_moonbeam.sh contracts/Proxy8.sol:Proxy8 --constructor-args 0x6c997Bf4Ff53f266308be9a3e80F7a50749C7f63 0x7102533B13b950c964efd346Ee15041E3e55413f


# BERRY TEST: ./scripts/deploy_moonbeam.sh contracts/YieldVault.sol:YieldVault --constructor-args 0xb9f1fa217c9a86915b4368e4ee9f079d6e5644a9 31536000 31536000 1500
# ./scripts/deploy_moonbeam.sh contracts/YieldVault.sol:YieldVault --constructor-args 0x434116a99619f2B465A137199C38c1Aab0353913 31536000 31536000 1500

# ./scripts/deploy_moonbeam.sh contracts/MultiSigWallet.sol:MultiSigWallet --constructor-args ["0xeaa6Ae2143Df7310f6e5F3b26dAFACC19A5163Fd","0xa6A357a1DED8ECEf56091DB77b4563914BE7b101","0x5D8B285e90B0F074609cDf42025BdA145D8A45Ff","0x41F6204E92AE9cA4079E68f3733a5152446A316f"] 3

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
# export RPC=https://moonbeam.unitedbloc.com:3000
export RPC=https://moonbeam.api.onfinality.io/rpc?apikey=7bf1dbfe-3539-4c1d-a3ba-5ad33a4b089a
# NOTE: Moonbeam is EOL (see docs/product-inventory.md §7); profile kept to prevent silent Diode ChainId fallback.
export FOUNDRY_PROFILE=moonbeam
forge config --json | python3 -c '
import json, sys
cfg = json.load(sys.stdin)
rems = cfg.get("remappings", [])
evm = cfg.get("evm_version")
expected_rem = "cross/=lib/moonbeam/"
expected_evm = "cancun"
cross_rems = [r for r in rems if r.startswith("cross") or ":cross" in r.split("=", 1)[0]]
if cross_rems != [expected_rem]:
    sys.exit(f"ABORT: expected exact single remapping {expected_rem!r}, got cross_remaps={cross_rems!r} (all={rems!r})")
if evm != expected_evm:
    sys.exit(f"ABORT: expected evm_version {expected_evm!r}, got {evm!r}")
'
# Cancun supported since RT3000 July 2024 https://forum.moonbeam.network/t/runtime-rt3000-schedule/1752/2
forge create --broadcast --evm-version cancun --optimize --optimizer-runs 200 --rpc-url $RPC --private-key $(cat diode_glmr.key) --verify --verifier=etherscan -e $(cat etherscan_api.key) $*
