// SPDX-License-Identifier: DIODE
pragma solidity ^0.7.6;
pragma experimental ABIEncoderV2;

import "./Assert.sol";
import "../contracts/Drive.sol";
import "../contracts/DriveMember.sol";
import "./forge-std/Test.sol";
import "cross/ChainId.sol";

/// @dev Opt-in read-only live RPC fork-upgrade proofs. Never broadcasts transactions.
///      Run with:
///        RUN_FORK_TESTS=true FOUNDRY_PROFILE=diode forge test --match-contract DriveForkUpgradeTest -vv
///        RUN_FORK_TESTS=true FOUNDRY_PROFILE=base  forge test --match-contract DriveForkUpgradeTest -vv
///        RUN_FORK_TESTS=true FOUNDRY_PROFILE=oasis forge test --match-contract DriveForkUpgradeTest -vv
contract DriveForkUpgradeTest is Test {
    bytes32 constant TARGET_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    // Live production proxies
    address constant DIODE_PE1_IDENTITY = 0x21913Fa7E43706FAa69F8982a1c81250516Dd55E; // v112
    address constant DIODE_MYA_DRIVE = 0x4b4B09d0240A27d6658fe54f05D66c1491e708cd; // v159
    address constant DIODE_BNS = 0xaF60fAA5cd840b724742f1AF116168276112d6A6;

    address constant BASE_PE1_IDENTITY = 0x8F614E71853bA27eb7331cD6E544b90569b97DA3; // v123
    address constant BASE_BNS = 0x87C1D1304944a9EA16aF18CB777E3CeE0D3dACEa;

    address constant OASIS_PE1_IDENTITY = 0x42F93e6196F6A9643bB7c4686aDcc0ffb4922Ead; // v122

    function _enabled() internal returns (bool) {
        if (!vm.envOr("RUN_FORK_TESTS", false)) {
            vm.skip(true);
            return false;
        }
        return true;
    }

    function _expectedDomainSeparator(address verifyingContract, uint256 chainId) internal pure returns (bytes32) {
        return keccak256(
            abi.encode(
                0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f,
                keccak256("DriveMember"),
                keccak256("116"),
                chainId,
                verifyingContract
            )
        );
    }

    function _selectFork(string memory rpcEnv, string memory defaultRpc, string memory blockEnv) internal {
        string memory rpc = vm.envOr(rpcEnv, defaultRpc);
        uint256 forkBlock = vm.envOr(blockEnv, uint256(0));
        if (forkBlock > 0) {
            vm.createSelectFork(rpc, forkBlock);
        } else {
            vm.createSelectFork(rpc);
        }
    }

    function _assertAddressArrayEqual(address[] memory actual, address[] memory expected, string memory label)
        internal
    {
        Assert.equal(actual.length, expected.length, label);
        for (uint256 i = 0; i < expected.length; i++) {
            Assert.equal(actual[i], expected[i], label);
        }
    }

    function testForkUpgradeDiodePe1V112ToV125() public {
        if (!_enabled()) return;
        if (ChainId.THIS != ChainId.DIODE) {
            vm.skip(true);
            return;
        }

        _selectFork("DIODE_RPC_URL", "https://eu2.prenet.diode.io:8443", "DIODE_FORK_BLOCK");

        DriveMember dm = DriveMember(DIODE_PE1_IDENTITY);
        Assert.equal(dm.Version(), int256(112), "live PE1 starts at v112");

        address ownerBefore = dm.owner();
        address[] memory membersBefore = dm.Members();
        address[] memory drivesBefore = dm.Drives();
        address driveBefore = dm.Drive();

        DriveMember newImpl = new DriveMember();
        vm.store(DIODE_PE1_IDENTITY, TARGET_SLOT, bytes32(uint256(address(newImpl))));

        Assert.equal(dm.Version(), int256(125), "forked PE1 upgraded to v125");
        Assert.equal(dm.Type(), "DriveMember", "Type() works");
        Assert.equal(dm.owner(), ownerBefore, "owner preserved");
        Assert.equal(dm.Drive(), driveBefore, "drive preserved");
        Assert.equal(dm.DOMAIN_SEPARATOR(), _expectedDomainSeparator(DIODE_PE1_IDENTITY, 15), "chainId=15 domain");
        // v112 Members() did not include owner() when owner wasn't explicitly added to slot 53;
        // v125 Members() adds owner() automatically (commit c649c9a).
        address[] memory membersAfter = dm.Members();
        bool ownerWasInBefore = false;
        for (uint256 i = 0; i < membersBefore.length; i++) {
            if (membersBefore[i] == ownerBefore) ownerWasInBefore = true;
            Assert.ok(dm.IsMember(membersBefore[i]), "member preserved");
        }
        Assert.ok(dm.IsMember(ownerBefore), "owner is member");
        Assert.equal(
            membersAfter.length,
            ownerWasInBefore ? membersBefore.length : membersBefore.length + 1,
            "members length matches v112 entries plus auto-included owner"
        );
        address[] memory drivesAfter = dm.Drives();
        Assert.equal(drivesAfter.length, drivesBefore.length, "drives length preserved");
        for (uint256 i = 0; i < drivesBefore.length; i++) {
            Assert.equal(drivesAfter[i], drivesBefore[i], "drive entry preserved");
        }

        // Exercise MembershipHistory + AddMember/RemoveMember on forked live state.
        address tmpDevice = address(0xFEEDC0DE);
        uint256 tStart = block.timestamp;
        vm.prank(ownerBefore);
        dm.AddMember(tmpDevice);
        Assert.equal(dm.MembershipHistoryStart(), tStart, "history started");
        Assert.equal(uint256(dm.MemberAt(tmpDevice, tStart).status), uint256(2), "tmpDevice Member");
        if (membersBefore.length > 0) {
            Assert.equal(
                uint256(dm.MemberAt(membersBefore[0], tStart).status), uint256(2), "existing member backfilled"
            );
        }
    }

    function testForkUpgradeDiodeMyaV159ToV162() public {
        if (!_enabled()) return;
        if (ChainId.THIS != ChainId.DIODE) {
            vm.skip(true);
            return;
        }

        _selectFork("DIODE_RPC_URL", "https://eu2.prenet.diode.io:8443", "DIODE_FORK_BLOCK");

        Drive drive = Drive(DIODE_MYA_DRIVE);
        Assert.equal(drive.Version(), int256(159), "live MYA starts at v159");

        address ownerBefore = drive.owner();
        string memory nameBefore = drive.Name();
        uint256 memberCountBefore = drive.MemberCount();
        address[] memory chatsBefore = drive.Chats();
        address[] memory joinCodesBefore = drive.JoinCodes();
        address[] memory wlBefore = drive.Whitelist();
        uint256 canisterBefore = drive.ZoneAvailabilityCanister();
        uint256 subZoneBefore = drive.IsSubZone();
        uint256 policyBefore = drive.ChatPolicy();

        Drive newImpl = new Drive(DIODE_BNS);
        vm.store(DIODE_MYA_DRIVE, TARGET_SLOT, bytes32(uint256(address(newImpl))));

        Assert.equal(drive.Version(), int256(162), "forked MYA upgraded to v162");
        Assert.equal(drive.Type(), "Drive", "Type() works");
        Assert.equal(drive.owner(), ownerBefore, "owner preserved");
        Assert.equal(drive.Name(), nameBefore, "name preserved");
        Assert.equal(drive.MemberCount(), memberCountBefore, "memberCount preserved");
        _assertAddressArrayEqual(drive.Chats(), chatsBefore, "chats preserved");
        _assertAddressArrayEqual(drive.JoinCodes(), joinCodesBefore, "joinCodes preserved");
        _assertAddressArrayEqual(drive.Whitelist(), wlBefore, "whitelist preserved");
        Assert.equal(drive.ZoneAvailabilityCanister(), canisterBefore, "canister preserved");
        Assert.equal(drive.IsSubZone(), subZoneBefore, "isSubZone preserved");
        Assert.equal(drive.ChatPolicy(), policyBefore, "chatPolicy preserved");

        uint256 tStart = block.timestamp;
        drive.EnsureMembershipHistory();
        Assert.equal(drive.MembershipHistoryStart(), tStart, "history started");
        Assert.equal(drive.RoleAt(ownerBefore, tStart).role, RoleType.Owner, "owner role backfilled");
        Assert.equal(uint256(drive.RoleAt(ownerBefore, tStart - 1).status), uint256(0), "pre-upgrade Unknown");
    }

    function testForkUpgradeBasePe1V123ToV125() public {
        if (!_enabled()) return;
        if (ChainId.THIS != ChainId.BASE) {
            vm.skip(true);
            return;
        }

        _selectFork("BASE_RPC_URL", "https://mainnet.base.org", "BASE_FORK_BLOCK");

        DriveMember dm = DriveMember(BASE_PE1_IDENTITY);
        Assert.equal(dm.Version(), int256(123), "live Base PE1 starts at v123");

        address ownerBefore = dm.owner();
        address[] memory membersBefore = dm.Members();
        address[] memory drivesBefore = dm.Drives();
        address[] memory wlBefore = dm.Whitelist();
        uint256 nonceBefore = dm.Nonce(ownerBefore);
        bytes32 domainBefore = dm.DOMAIN_SEPARATOR();

        DriveMember newImpl = new DriveMember();
        vm.store(BASE_PE1_IDENTITY, TARGET_SLOT, bytes32(uint256(address(newImpl))));

        Assert.equal(dm.Version(), int256(125), "forked Base PE1 upgraded to v125");
        Assert.equal(dm.owner(), ownerBefore, "owner preserved");
        Assert.equal(dm.DOMAIN_SEPARATOR(), domainBefore, "DOMAIN_SEPARATOR identical on Base");
        Assert.equal(dm.DOMAIN_SEPARATOR(), _expectedDomainSeparator(BASE_PE1_IDENTITY, 8453), "chainId=8453 domain");
        Assert.equal(dm.Nonce(ownerBefore), nonceBefore, "nonce preserved");
        _assertAddressArrayEqual(dm.Members(), membersBefore, "members preserved");
        _assertAddressArrayEqual(dm.Drives(), drivesBefore, "drives preserved");
        _assertAddressArrayEqual(dm.Whitelist(), wlBefore, "whitelist preserved");

        uint256 tStart = block.timestamp;
        dm.EnsureMembershipHistory();
        Assert.equal(dm.MembershipHistoryStart(), tStart, "history started");
        Assert.equal(uint256(dm.MemberAt(ownerBefore, tStart).status), uint256(2), "owner backfilled");
    }

    function testForkUpgradeOasisPe1V122ToV125() public {
        if (!_enabled()) return;
        if (ChainId.THIS != ChainId.OASIS) {
            vm.skip(true);
            return;
        }

        // Oasis Sapphire encrypts contract storage, so only non-confidential slots/metadata
        // (Version, DOMAIN_SEPARATOR, Type) are observable via standard eth_getStorageAt fork.
        _selectFork("OASIS_RPC_URL", "https://sapphire.oasis.io", "OASIS_FORK_BLOCK");

        DriveMember dm = DriveMember(OASIS_PE1_IDENTITY);
        Assert.equal(dm.Version(), int256(122), "live Oasis PE1 starts at v122");
        bytes32 domainBefore = dm.DOMAIN_SEPARATOR();

        DriveMember newImpl = new DriveMember();
        vm.store(OASIS_PE1_IDENTITY, TARGET_SLOT, bytes32(uint256(address(newImpl))));

        Assert.equal(dm.Version(), int256(125), "forked Oasis PE1 upgraded to v125");
        Assert.equal(dm.Type(), "DriveMember", "Type() works on Oasis");
        Assert.equal(dm.DOMAIN_SEPARATOR(), domainBefore, "DOMAIN_SEPARATOR identical on Oasis");
        Assert.equal(
            dm.DOMAIN_SEPARATOR(), _expectedDomainSeparator(OASIS_PE1_IDENTITY, 0x5afe), "chainId=23294 domain"
        );
    }
}
