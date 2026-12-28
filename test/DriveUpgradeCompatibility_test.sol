// SPDX-License-Identifier: DIODE
pragma solidity ^0.7.6;
pragma experimental ABIEncoderV2;

import "./Assert.sol";
import "./CallForwarder.sol";
import "../contracts/BNS.sol";
import "../contracts/Drive.sol";
import "../contracts/DriveFactory.sol";
import "../contracts/DriveMember.sol";
import "../contracts/Group.sol";
import "../contracts/MembershipHistory.sol";
import "../contracts/ProtectedRoleGroup.sol";
import "../contracts/Roles.sol";
import "../contracts/deps/SetReverseLocation.sol";
import "./forge-std/Test.sol";
import "cross/ChainId.sol";

/// @dev Minimal historical DriveMember v112/v114 layout (slots 0..55; slots 56..59 unused/zero).
contract DriveMemberV112Layout is Group {
    using Set for Set.Data;

    bool protected;
    address drive;
    address[] additional_drives;

    function Version() external pure returns (int256) {
        return 112;
    }

    function AddMember(address _member) external {
        members.Add(_member);
        update_change_tracker();
    }

    function SetDrive(address _drive) external {
        drive = _drive;
    }

    function Protect(bool _protect) external {
        protected = _protect;
    }

    function AddDrive(address _drive) external {
        additional_drives.push(_drive);
    }

    function Drives() external view returns (address[] memory) {
        return additional_drives;
    }
}

/// @dev Historical DriveMember v122/v123/v124 layout (slots 0..59, identical to v125).
///      Uses ChainId.THIS instead of chainid() so this test harness compiles under Constantinople too.
contract DriveMemberV122Layout is Group {
    using Set for Set.Data;
    using SetReverseLocation for SetReverseLocation.Data;

    bytes32 internal constant OWNER_SLOT = 0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    bool protected;
    address drive;
    SetReverseLocation.Data additional_drives;
    Set.Data whitelist;
    mapping(address => uint256) nonces;

    function Version() external pure virtual returns (int256) {
        return 122;
    }

    function proxy_owner() internal view returns (address) {
        address proxyAdmin;
        assembly {
            proxyAdmin := sload(OWNER_SLOT)
        }
        return proxyAdmin;
    }

    function Protect(bool _protect) external {
        protected = _protect;
    }

    function SetDrive(address _drive) external {
        drive = _drive;
    }

    function AddMember(address _member) external {
        members.Add(_member);
    }

    function AddDrive(address _drive) external {
        additional_drives.Add(_drive);
    }

    function AddWhitelist(address _reader) external {
        whitelist.Add(_reader);
    }

    function Drives() external view returns (address[] memory) {
        return additional_drives.Members();
    }

    function Whitelist() external view returns (address[] memory) {
        return whitelist.Members();
    }

    function Nonce(address sender) external view returns (uint256) {
        return nonces[sender];
    }

    function SetNonceForTest(address sender, uint256 nonce) external {
        nonces[sender] = nonce;
    }

    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        return keccak256(
            abi.encode(
                0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f,
                keccak256("DriveMember"),
                keccak256("116"),
                ChainId.THIS,
                address(this)
            )
        );
    }

    function TransactionDigest(uint256 nonce, uint256 deadline, address dst, bytes memory data)
        public
        view
        returns (bytes32)
    {
        bytes32 structHash = keccak256(
            abi.encode(
                keccak256("Transaction(uint256 nonce,uint256 deadline,address dst,bytes data)"),
                nonce,
                deadline,
                dst,
                keccak256(data)
            )
        );
        return keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR(), structHash));
    }

    function SubmitMetaTransaction(
        uint256 nonce,
        uint256 deadline,
        address dst,
        bytes memory data,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) public {
        require(block.timestamp < deadline, "Transaction expired");
        bytes32 digest = TransactionDigest(nonce, deadline, dst, data);
        address signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "Invalid signature");
        require(owner() == signer || members.IsMember(signer), "Invalid signer");
        require(nonces[signer] == nonce, "Invalid nonce");
        nonces[signer]++;
        require(external_call(dst, data.length, data), "General Transaction failed");
    }

    /// @dev Matches DriveMember v122 (commit 865043e), which uses moveOwnership.
    function FactoryUpgrade(
        bytes32 _salt,
        address _target,
        uint8 v,
        uint256 nonce,
        uint256 deadline,
        bytes32 r,
        bytes32 s
    ) public virtual {
        IDriveFactory dst = IDriveFactory(proxy_owner());
        require(dst != IDriveFactory(0), "Invalid factory");
        require(dst.Create2Address(_salt) == address(this), "Invalid salt");
        bytes32 digest = TransactionDigest(nonce, deadline, address(dst), abi.encode(_target));
        address signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "Invalid signature");
        require(nonces[signer] == nonce, "Invalid nonce");
        nonces[signer]++;

        require(signer == owner(), "Invalid signer");
        OwnableInitializable.moveOwnership(payable(address(this)));
        dst.Upgrade(_salt, _target);
        OwnableInitializable.moveOwnership(payable(signer));
    }
}

/// @dev Exact reproduction of DriveMember v121 (commit c8ebd07) FactoryUpgrade bug:
///      calls OwnableInitializable.transferOwnership (which enforces onlyOwner against msg.sender)
///      instead of OwnableInitializable.moveOwnership.
contract DriveMemberV121BugRepro is DriveMemberV122Layout {
    function Version() external pure override returns (int256) {
        return 121;
    }

    function FactoryUpgrade(
        bytes32 _salt,
        address _target,
        uint8 v,
        uint256 nonce,
        uint256 deadline,
        bytes32 r,
        bytes32 s
    ) public override {
        IDriveFactory dst = IDriveFactory(proxy_owner());
        require(dst != IDriveFactory(0), "Invalid factory");
        require(dst.Create2Address(_salt) == address(this), "Invalid salt");
        bytes32 digest = TransactionDigest(nonce, deadline, address(dst), abi.encode(_target));
        address signer = ecrecover(digest, v, r, s);
        require(signer != address(0), "Invalid signature");
        require(nonces[signer] == nonce, "Invalid nonce");
        nonces[signer]++;

        require(signer == owner(), "Invalid signer");
        OwnableInitializable.transferOwnership(payable(address(this)));
        dst.Upgrade(_salt, _target);
        OwnableInitializable.transferOwnership(payable(signer));
    }
}

/// @dev Historical Drive v159/v160/v161 layout (slots 0..66, identical to v162).
contract DriveV159Layout is ProtectedRoleGroup {
    using Set for Set.Data;

    address password_address;
    uint256 password_nonce;
    bytes bns_name;
    uint256 bns_members;
    Set.Data chats;
    mapping(address => address) chat_contracts;

    struct JoinCodeInfo {
        address secret;
        uint256 nonce;
        uint256 expiry_time;
        uint256 expiry_count;
        uint256 target_role;
    }

    Set.Data join_code_set;
    mapping(address => JoinCodeInfo) join_code_data;
    Set.Data whitelist;

    struct SeedArgs {
        address admin;
        address member;
        address reader;
        address pwd;
        uint256 pwdNonce;
        bytes bnsName;
        uint256 bnsMembers;
        address chatKey;
        address chatAddr;
        address joinSecret;
        uint256 joinExpiry;
        address wl;
        uint256 canisterId;
        uint256 isSubZone;
        uint256 chatPolicy;
        bytes32 callToken;
    }

    function Version() external pure returns (int256) {
        return 159;
    }

    function seedDriveState(SeedArgs memory a) external onlyOwner {
        _add(a.admin, RoleType.Admin);
        _add(a.member, RoleType.Member);
        _add(a.reader, RoleType.Reader);
        password_address = a.pwd;
        password_nonce = a.pwdNonce;
        bns_name = a.bnsName;
        bns_members = a.bnsMembers;
        chats.Add(a.chatAddr);
        chat_contracts[a.chatKey] = a.chatAddr;
        join_code_set.Add(a.joinSecret);
        join_code_data[a.joinSecret] = JoinCodeInfo({
            secret: a.joinSecret, nonce: 7, expiry_time: a.joinExpiry, expiry_count: 3, target_role: RoleType.Member
        });
        whitelist.Add(a.wl);
        SetOwnerValue(0x4f5b877fc6f89e4eb4a78282b3e325dae98e3ff97e431f92ea166ec4cde34362, a.canisterId);
        SetOwnerValue(0x51d48f6e8985f585e881800bfe8a3856fc04f972ebedf01b34cf2df03ab26523, a.isSubZone);
        SetOwnerValue(0x49e57aa992e5de22b558be0b543e407c5904932d266a879f59862be2b101d54f, a.chatPolicy);
        SetOwnerValue(uint256(keccak256("canister_call_token")), uint256(a.callToken));
    }
}

contract DummyPing {
    uint256 public count;

    function ping() external {
        count += 1;
    }
}

contract DriveUpgradeCompatibilityTest is Test {
    bytes32 constant EIP712_DOMAIN_TYPEHASH = 0x8b73c3c69bb8fe3d512ecc4cf759cc79239f7b179b0ffacaa9a75d522b39400f;
    bytes32 constant MEMBERSHIP_HISTORY_SLOT = keccak256("diode.membership.history.v1");
    bytes32 constant TARGET_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    uint8 constant STATUS_UNKNOWN = 0;
    uint8 constant STATUS_NONE = 1;
    uint8 constant STATUS_MEMBER = 2;

    DriveFactory factory;
    BNS bns;
    DriveMember dmV125Impl;
    Drive driveV162Impl;

    function setUp() public {
        vm.warp(1_750_000_000);
        factory = new DriveFactory();
        bns = new BNS();
        dmV125Impl = new DriveMember();
        driveV162Impl = new Drive(address(bns));
    }

    function _expectedDomainSeparator(address verifyingContract, uint256 chainId) internal pure returns (bytes32) {
        return keccak256(
            abi.encode(EIP712_DOMAIN_TYPEHASH, keccak256("DriveMember"), keccak256("116"), chainId, verifyingContract)
        );
    }

    function _expectedProfileChainId() internal view returns (uint256) {
        bytes32 profileHash = keccak256(bytes(vm.envOr("FOUNDRY_PROFILE", string("default"))));
        if (profileHash == keccak256("default") || profileHash == keccak256("diode")) {
            return 15;
        }
        if (profileHash == keccak256("base")) {
            return 8453;
        }
        if (profileHash == keccak256("oasis")) {
            return 23294;
        }
        if (profileHash == keccak256("moonbeam")) {
            return 1284;
        }
        revert("unknown FOUNDRY_PROFILE");
    }

    function _historyLenSlot(address member) internal pure returns (bytes32) {
        return keccak256(abi.encode(member, uint256(MEMBERSHIP_HISTORY_SLOT) + 1));
    }

    function _clearMembershipHistoryFor(address proxy, address member) internal {
        bytes32 lenSlot = _historyLenSlot(member);
        uint256 len = uint256(vm.load(proxy, lenSlot));
        uint256 arrayBase = uint256(keccak256(abi.encode(lenSlot)));
        for (uint256 i = 0; i < len; i++) {
            vm.store(proxy, bytes32(arrayBase + i * 2), bytes32(0));
            vm.store(proxy, bytes32(arrayBase + i * 2 + 1), bytes32(0));
        }
        vm.store(proxy, lenSlot, bytes32(0));
    }

    function _clearMembershipHistory(address proxy, address[] memory trackedMembers) internal {
        // Fresh Group.initialize() sets historyStart and seeds intervals; clear both so the test
        // accurately simulates upgrading a pre-v124/pre-v161 proxy with no MembershipHistory state.
        vm.store(proxy, MEMBERSHIP_HISTORY_SLOT, bytes32(0));
        for (uint256 i = 0; i < trackedMembers.length; i++) {
            _clearMembershipHistoryFor(proxy, trackedMembers[i]);
        }
    }

    function testDomainSeparatorMatchesChainProfile() public {
        uint256 expectedChainId = _expectedProfileChainId();
        Assert.equal(ChainId.THIS, expectedChainId, "ChainId.THIS must match FOUNDRY_PROFILE");
        bytes32 salt = keccak256("domain-separator-profile");
        DriveMember dm = DriveMember(factory.Create(payable(address(this)), salt, address(dmV125Impl)));
        bytes32 expected = _expectedDomainSeparator(address(dm), expectedChainId);
        Assert.equal(dm.DOMAIN_SEPARATOR(), expected, "DOMAIN_SEPARATOR must use profile chain ID");
    }

    struct DmTestFixture {
        uint256 ownerKey;
        address ownerAddr;
        address device1;
        address device2;
        address device3;
        address drive1;
        address drive2;
        address primaryDrive;
        address reader1;
        address stranger;
        bytes32 domainBefore;
    }

    function _assertMemberBackfilled(DriveMember post, address member, uint256 tStart, string memory label) internal {
        MembershipHistory.MembershipAtResult memory hist = post.MemberAt(member, tStart);
        Assert.equal(uint256(hist.status), uint256(STATUS_MEMBER), label);
        Assert.equal(hist.validFrom, tStart, "backfill validFrom matches post-upgrade write");
    }

    function _verifyV122PostUpgrade(DriveMember post, DmTestFixture memory f) internal {
        Assert.equal(post.Version(), int256(125), "upgraded version is 125");
        Assert.equal(post.Type(), "DriveMember", "type is DriveMember");
        Assert.equal(post.DOMAIN_SEPARATOR(), f.domainBefore, "DOMAIN_SEPARATOR identical across upgrade");
        Assert.equal(post.owner(), f.ownerAddr, "owner preserved");

        vm.startPrank(f.ownerAddr);
        Assert.equal(post.MembershipHistoryStart(), uint256(0), "history not started until first post-upgrade write");
        Assert.equal(post.Drive(), f.primaryDrive, "drive preserved");
        Assert.equal(post.Nonce(f.ownerAddr), uint256(4), "nonce preserved");
        Assert.ok(post.IsMember(f.ownerAddr), "owner still member");
        Assert.ok(post.IsMember(f.device1), "device1 still member");
        Assert.ok(post.IsMember(f.device2), "device2 still member");
        Assert.ok(!post.IsMember(f.stranger), "stranger not member");

        address[] memory drivesAfter = post.Drives();
        Assert.equal(drivesAfter.length, 2, "additional_drives length preserved");
        Assert.equal(drivesAfter[0], f.drive1, "drive1 preserved");
        Assert.equal(drivesAfter[1], f.drive2, "drive2 preserved");

        address[] memory wlAfter = post.Whitelist();
        Assert.equal(wlAfter.length, 1, "whitelist length preserved");
        Assert.equal(wlAfter[0], f.reader1, "reader1 preserved");
        Assert.equal(post.Members().length, 3, "members count preserved (owner + 2 devices)");
        vm.stopPrank();

        // Protected mode must still block non-owner member writes (Proxy.sol strips revert data).
        vm.prank(f.device1);
        vm.expectRevert();
        post.AddMember(f.device3);

        // First post-upgrade mutation starts MembershipHistory and backfills existing members.
        uint256 tUpgradeWrite = block.timestamp;
        vm.prank(f.ownerAddr);
        post.AddMember(f.device3);

        vm.startPrank(f.ownerAddr);
        Assert.equal(post.MembershipHistoryStart(), tUpgradeWrite, "history started on first mutation");
        Assert.equal(
            uint256(post.MemberAt(f.ownerAddr, tUpgradeWrite - 1).status),
            uint256(STATUS_UNKNOWN),
            "pre-upgrade Unknown"
        );
        _assertMemberBackfilled(post, f.ownerAddr, tUpgradeWrite, "owner backfilled");
        _assertMemberBackfilled(post, f.device1, tUpgradeWrite, "device1 backfilled");
        Assert.equal(
            uint256(post.MemberAt(f.device3, tUpgradeWrite).status), uint256(STATUS_MEMBER), "device3 recorded"
        );

        // RemoveMember closes interval; MemberAt keeps historic proof.
        vm.warp(tUpgradeWrite + 60);
        uint256 tLeave = block.timestamp;
        post.RemoveMember(f.device1);
        Assert.ok(!post.IsMember(f.device1), "device1 removed");
        MembershipHistory.MembershipAtResult memory hist = post.MemberAt(f.device1, tUpgradeWrite + 10);
        Assert.equal(uint256(hist.status), uint256(STATUS_MEMBER), "historic device1 membership preserved");
        Assert.equal(hist.validFrom, tUpgradeWrite, "validFrom matches backfill");
        Assert.equal(hist.validTo, tLeave, "validTo matches leave");
        Assert.equal(uint256(post.MemberAt(f.device1, tLeave).status), uint256(STATUS_NONE), "after leave is None");

        // RemoveDrive works on v122+ (SetReverseLocation indexes populated).
        post.RemoveDrive(f.drive1);
        Assert.equal(post.Drives().length, 1, "drive1 removed cleanly");
        Assert.equal(post.Drives()[0], f.drive2, "drive2 remains");

        // Meta-transaction continues seamlessly from preserved nonce 4 -> 5.
        DummyPing ping = new DummyPing();
        bytes memory pingData = abi.encodeWithSignature("ping()");
        uint256 deadline = block.timestamp + 1 hours;
        bytes32 digest = post.TransactionDigest(4, deadline, address(ping), pingData);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(f.ownerKey, digest);
        post.SubmitMetaTransaction(4, deadline, address(ping), pingData, v, r, s);
        Assert.equal(ping.count(), uint256(1), "meta-tx executed post-upgrade");
        Assert.equal(post.Nonce(f.ownerAddr), uint256(5), "nonce incremented from 4 to 5");
        vm.stopPrank();
    }

    function testDriveMemberUpgradeFromV122PreservesStateAndDomainSeparator() public {
        DmTestFixture memory f;
        f.ownerKey = 0xA11CE;
        f.ownerAddr = vm.addr(f.ownerKey);
        f.device1 = address(0x1001);
        f.device2 = address(0x1002);
        f.device3 = address(0x1003);
        f.drive1 = address(0x2001);
        f.drive2 = address(0x2002);
        f.primaryDrive = address(0x2000);
        f.reader1 = address(0x3001);
        f.stranger = address(0x9999);

        DriveMemberV122Layout oldImpl = new DriveMemberV122Layout();
        bytes32 salt = keccak256("dm-v122-to-v125");
        address proxy = factory.Create(payable(f.ownerAddr), salt, address(oldImpl));
        address[] memory tracked = new address[](1);
        tracked[0] = f.ownerAddr;
        _clearMembershipHistory(proxy, tracked);
        Assert.equal(
            uint256(vm.load(proxy, _historyLenSlot(f.ownerAddr))), uint256(0), "owner history intervals cleared"
        );

        DriveMemberV122Layout pre = DriveMemberV122Layout(proxy);
        pre.AddMember(f.device1);
        pre.AddMember(f.device2);
        pre.SetDrive(f.primaryDrive);
        pre.AddDrive(f.drive1);
        pre.AddDrive(f.drive2);
        pre.AddWhitelist(f.reader1);
        pre.Protect(true);
        pre.SetNonceForTest(f.ownerAddr, 4);

        uint256 expectedChainId = _expectedProfileChainId();
        Assert.equal(ChainId.THIS, expectedChainId, "ChainId.THIS matches FOUNDRY_PROFILE");
        f.domainBefore = pre.DOMAIN_SEPARATOR();
        Assert.equal(
            f.domainBefore,
            _expectedDomainSeparator(proxy, expectedChainId),
            "pre-upgrade DOMAIN_SEPARATOR matches profile chain ID"
        );

        // Advance time so assertions prove MembershipHistory backfills at the post-upgrade timestamp.
        vm.warp(block.timestamp + 1000);

        // Upgrade via direct owner call to DriveFactory (same storage transition as FactoryUpgrade).
        vm.prank(f.ownerAddr);
        factory.Upgrade(salt, address(dmV125Impl));

        _verifyV122PostUpgrade(DriveMember(proxy), f);
    }

    function _signFactoryUpgrade(uint256 ownerKey, address proxy, uint256 nonce, uint256 deadline, address nextImpl)
        internal
        view
        returns (uint8 v, bytes32 r, bytes32 s)
    {
        bytes32 digest = DriveMember(proxy).TransactionDigest(nonce, deadline, address(factory), abi.encode(nextImpl));
        return vm.sign(ownerKey, digest);
    }

    function testDriveMemberUpgradeFromV122ViaFactoryUpgrade() public {
        uint256 ownerKey = 0xB0B;
        address ownerAddr = vm.addr(ownerKey);

        DriveMemberV122Layout oldImpl = new DriveMemberV122Layout();
        bytes32 salt = keccak256("dm-v125-factory-upgrade");
        address proxy = factory.Create(payable(ownerAddr), salt, address(oldImpl));
        DriveMemberV122Layout v122 = DriveMemberV122Layout(proxy);
        uint256 expectedChainId = _expectedProfileChainId();
        bytes32 domainBefore = v122.DOMAIN_SEPARATOR();
        Assert.equal(
            domainBefore,
            _expectedDomainSeparator(proxy, expectedChainId),
            "v122 DOMAIN_SEPARATOR matches profile chain ID"
        );

        // 1. Relayer submits FactoryUpgrade directly from v122 -> v125 (succeeds via moveOwnership).
        uint256 deadline = block.timestamp + 1 hours;
        (uint8 v, bytes32 r, bytes32 s) = _signFactoryUpgrade(ownerKey, proxy, 0, deadline, address(dmV125Impl));
        vm.prank(address(0x7E1A));
        v122.FactoryUpgrade(salt, address(dmV125Impl), v, 0, deadline, r, s);
        Assert.equal(
            vm.load(proxy, TARGET_SLOT),
            bytes32(uint256(address(dmV125Impl))),
            "TARGET_SLOT updated to v125 by v122 FactoryUpgrade"
        );

        DriveMember dm = DriveMember(proxy);
        Assert.equal(dm.Version(), int256(125), "upgraded from v122 to v125 via FactoryUpgrade");
        Assert.equal(dm.owner(), ownerAddr, "owner restored after v122 FactoryUpgrade");
        Assert.equal(dm.DOMAIN_SEPARATOR(), domainBefore, "DOMAIN_SEPARATOR unchanged after v122 FactoryUpgrade");
        vm.prank(ownerAddr);
        Assert.equal(dm.Nonce(ownerAddr), uint256(1), "nonce incremented to 1 after v122 FactoryUpgrade");

        // 2. Relayer submits FactoryUpgrade from v125 -> nextImpl.
        DriveMember nextImpl = new DriveMember();
        (v, r, s) = _signFactoryUpgrade(ownerKey, proxy, 1, deadline, address(nextImpl));
        vm.prank(address(0x7E1A));
        dm.FactoryUpgrade(salt, address(nextImpl), v, 1, deadline, r, s);
        Assert.equal(
            vm.load(proxy, TARGET_SLOT),
            bytes32(uint256(address(nextImpl))),
            "TARGET_SLOT updated to nextImpl by v125 FactoryUpgrade"
        );
        Assert.equal(dm.owner(), ownerAddr, "owner restored after v125 FactoryUpgrade");
        Assert.equal(dm.DOMAIN_SEPARATOR(), domainBefore, "DOMAIN_SEPARATOR unchanged after v125 FactoryUpgrade");
        vm.prank(ownerAddr);
        Assert.equal(dm.Nonce(ownerAddr), uint256(2), "nonce incremented to 2 after v125 FactoryUpgrade");
    }

    struct V112Fixture {
        address ownerAddr;
        address device1;
        address device2;
        address drive1;
        address drive2;
        address drive3;
        address primaryDrive;
    }

    function testDriveMemberUpgradeFromV112LayoutPreservesCoreState() public {
        V112Fixture memory f = V112Fixture({
            ownerAddr: address(0x1120),
            device1: address(0x1121),
            device2: address(0x1122),
            drive1: address(0x2112),
            drive2: address(0x2113),
            drive3: address(0x2114),
            primaryDrive: address(0x2100)
        });

        DriveMemberV112Layout oldImpl = new DriveMemberV112Layout();
        bytes32 salt = keccak256("dm-v112-to-v125");
        address proxy = factory.Create(payable(f.ownerAddr), salt, address(oldImpl));
        address[] memory tracked = new address[](1);
        tracked[0] = f.ownerAddr;
        _clearMembershipHistory(proxy, tracked);
        Assert.equal(
            uint256(vm.load(proxy, _historyLenSlot(f.ownerAddr))), uint256(0), "owner history intervals cleared"
        );

        DriveMemberV112Layout pre = DriveMemberV112Layout(proxy);
        pre.AddMember(f.device1);
        pre.SetDrive(f.primaryDrive);
        pre.AddDrive(f.drive1);
        pre.AddDrive(f.drive2);

        // Confirm slot 56 (additional_drives.indexes in v125) is zero on v112 layout.
        Assert.equal(uint256(vm.load(proxy, bytes32(uint256(56)))), uint256(0), "slot 56 is empty on v112");

        // Advance time so assertions prove MembershipHistory backfills at the post-upgrade timestamp.
        vm.warp(block.timestamp + 1000);

        // Upgrade via direct owner call (Diode L1 path for version < 120).
        vm.prank(f.ownerAddr);
        factory.Upgrade(salt, address(dmV125Impl));

        DriveMember post = DriveMember(proxy);
        Assert.equal(post.Version(), int256(125), "upgraded to v125");
        Assert.equal(post.owner(), f.ownerAddr, "owner preserved");
        uint256 expectedChainId = _expectedProfileChainId();
        Assert.equal(ChainId.THIS, expectedChainId, "ChainId.THIS matches FOUNDRY_PROFILE");
        Assert.equal(
            post.DOMAIN_SEPARATOR(),
            _expectedDomainSeparator(proxy, expectedChainId),
            "DOMAIN_SEPARATOR uses profile chain ID"
        );

        vm.startPrank(f.ownerAddr);
        Assert.equal(post.Drive(), f.primaryDrive, "drive preserved");
        Assert.ok(post.IsMember(f.ownerAddr), "owner is member");
        Assert.ok(post.IsMember(f.device1), "device1 is member");
        Assert.equal(post.Members().length, 2, "members preserved");
        Assert.equal(post.Whitelist().length, 0, "whitelist empty");
        Assert.equal(post.Nonce(f.ownerAddr), uint256(0), "nonce starts at 0");

        address[] memory drives = post.Drives();
        Assert.equal(drives.length, 2, "legacy additional_drives preserved");
        Assert.equal(drives[0], f.drive1, "legacy drive1 preserved");
        Assert.equal(drives[1], f.drive2, "legacy drive2 preserved");

        _verifyV112DrivesAndHistory(post, f.ownerAddr, f.device1, f.device2, f.drive1, f.drive2, f.drive3);
        vm.stopPrank();
    }

    function _verifyV112DrivesAndHistory(
        DriveMember post,
        address ownerAddr,
        address device1,
        address device2,
        address drive1,
        address drive2,
        address drive3
    ) internal {
        // Documented caveat: pre-v116 drives lack SetReverseLocation index entries in slot 56.
        // RemoveDrive is a no-op for legacy entries, and AddDrive(drive1) appends a duplicate
        // because IsMember() only checks slot-56 indexes.
        post.RemoveDrive(drive1);
        Assert.equal(post.Drives().length, 2, "legacy drive1 without slot-56 index is not removed by RemoveDrive");
        post.AddDrive(drive1);
        address[] memory dupDrives = post.Drives();
        Assert.equal(dupDrives.length, 3, "AddDrive appends duplicate for pre-v116 drive without slot-56 index");
        Assert.equal(dupDrives[0], drive1, "original legacy drive1 remains at index 0");
        Assert.equal(dupDrives[1], drive2, "legacy drive2 remains at index 1");
        Assert.equal(dupDrives[2], drive1, "duplicate drive1 appended at index 2");
        post.RemoveDrive(drive1);
        Assert.equal(post.Drives().length, 2, "RemoveDrive only removes the newly indexed duplicate");

        // New drives added post-upgrade populate slot-56 indexes and remove cleanly.
        post.AddDrive(drive3);
        Assert.equal(post.Drives().length, 3, "drive3 added");
        post.RemoveDrive(drive3);
        Assert.equal(post.Drives().length, 2, "drive3 removed cleanly");

        // Membership history starts cleanly on first AddMember after upgrade.
        uint256 tWrite = block.timestamp;
        post.AddMember(device2);
        Assert.equal(post.MembershipHistoryStart(), tWrite, "history started");
        _assertMemberBackfilled(post, ownerAddr, tWrite, "owner backfilled");
        _assertMemberBackfilled(post, device1, tWrite, "device1 backfilled");
        Assert.equal(uint256(post.MemberAt(device2, tWrite).status), uint256(STATUS_MEMBER), "device2 tracked");
    }

    function testDriveMemberV121FactoryUpgradeAlwaysRevertsButDirectUpgradeWorks() public {
        uint256 ownerKey = 0x1210;
        address ownerAddr = vm.addr(ownerKey);

        DriveMemberV121BugRepro v121Impl = new DriveMemberV121BugRepro();
        bytes32 salt = keccak256("dm-v121-audit");
        address proxy = factory.Create(payable(ownerAddr), salt, address(v121Impl));
        DriveMemberV121BugRepro v121 = DriveMemberV121BugRepro(proxy);

        Assert.equal(v121.Version(), int256(121), "initial version is 121");

        uint256 deadline = block.timestamp + 1 hours;
        bytes32 digest = v121.TransactionDigest(0, deadline, address(factory), abi.encode(address(dmV125Impl)));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(ownerKey, digest);

        // 1. Relayer call reverts on the FIRST transferOwnership(address(this)).
        //    (Proxy.sol executes `revert(0, 0)` on delegatecall failure, discarding the inner
        //    "Ownable: caller is not the owner" string.)
        vm.prank(address(0xBEEF));
        vm.expectRevert();
        v121.FactoryUpgrade(salt, address(dmV125Impl), v, 0, deadline, r, s);

        // 2. Even calling directly as owner reverts on the SECOND transferOwnership(signer),
        //    because the first call already changed _owner to address(this) while msg.sender is still ownerAddr.
        vm.prank(ownerAddr);
        vm.expectRevert();
        v121.FactoryUpgrade(salt, address(dmV125Impl), v, 0, deadline, r, s);

        // 3. Direct DriveFactory.Upgrade called by owner bypasses FactoryUpgrade and succeeds cleanly.
        vm.prank(ownerAddr);
        factory.Upgrade(salt, address(dmV125Impl));
        Assert.equal(DriveMember(proxy).Version(), int256(125), "direct owner Upgrade rescues v121 to v125");
        Assert.equal(DriveMember(proxy).owner(), ownerAddr, "owner intact after direct Upgrade");
    }

    function _verifyDriveHistoryAfterUpgrade(Drive post, address admin, address member, address reader) internal {
        address newcomer = address(0xD005);
        address stranger = address(0xD099);
        address ownerAddr = post.owner();

        uint256 tStart = block.timestamp;
        post.EnsureMembershipHistory();
        Assert.equal(post.MembershipHistoryStart(), tStart, "history started");
        Assert.equal(uint256(post.RoleAt(admin, tStart - 1).status), uint256(STATUS_UNKNOWN), "pre-upgrade Unknown");
        Assert.equal(uint256(post.RoleAt(ownerAddr, tStart).status), uint256(STATUS_MEMBER), "owner backfilled");
        Assert.equal(post.RoleAt(ownerAddr, tStart).role, RoleType.Owner, "owner role backfilled");
        Assert.equal(post.RoleAt(ownerAddr, tStart).validFrom, tStart, "owner backfill validFrom matches upgrade");
        Assert.equal(uint256(post.RoleAt(admin, tStart).status), uint256(STATUS_MEMBER), "admin backfilled");
        Assert.equal(post.RoleAt(admin, tStart).role, RoleType.Admin, "admin role backfilled");
        Assert.equal(post.RoleAt(admin, tStart).validFrom, tStart, "admin backfill validFrom matches upgrade");
        Assert.equal(post.RoleAt(member, tStart).role, RoleType.Member, "member role backfilled");
        Assert.equal(post.RoleAt(member, tStart).validFrom, tStart, "member backfill validFrom matches upgrade");
        Assert.equal(post.RoleAt(reader, tStart).role, RoleType.Reader, "reader role backfilled");
        Assert.equal(post.RoleAt(reader, tStart).validFrom, tStart, "reader backfill validFrom matches upgrade");

        post.AddMember(newcomer, RoleType.Member);
        vm.warp(tStart + 30);
        uint256 tLeave = block.timestamp;
        post.RemoveMember(newcomer);
        Assert.equal(post.Role(newcomer), RoleType.None, "newcomer removed");
        Assert.equal(
            uint256(post.RoleAt(newcomer, tStart + 5).status), uint256(STATUS_MEMBER), "newcomer historic Member"
        );
        Assert.equal(post.RoleAt(newcomer, tStart + 5).validTo, tLeave, "newcomer validTo");
        Assert.equal(uint256(post.RoleAt(newcomer, tLeave).status), uint256(STATUS_NONE), "newcomer post-leave None");
        vm.stopPrank();

        // Reader gate check on Oasis profile vs open read on Diode/Base.
        uint256 expectedChainId = _expectedProfileChainId();
        Assert.equal(ChainId.THIS, expectedChainId, "ChainId.THIS matches FOUNDRY_PROFILE");
        if (expectedChainId == 23294) {
            vm.prank(stranger);
            vm.expectRevert();
            post.RoleAt(admin, tStart);
        } else {
            vm.prank(stranger);
            Assert.equal(post.RoleAt(admin, tStart).role, RoleType.Admin, "non-oasis open read");
        }
    }

    function testDriveUpgradeFromV159PreservesAllStateAndHistory() public {
        address ownerAddr = address(0xD001);
        DriveV159Layout oldImpl = new DriveV159Layout();
        bytes32 salt = keccak256("drive-v159-to-v162");
        address proxy = factory.Create(payable(ownerAddr), salt, address(oldImpl));

        DriveV159Layout.SeedArgs memory s = DriveV159Layout.SeedArgs({
            admin: address(0xD002),
            member: address(0xD003),
            reader: address(0xD004),
            pwd: address(0xD010),
            pwdNonce: 42,
            bnsName: bytes("drive-legacytest"),
            bnsMembers: 1000,
            chatKey: address(0xD020),
            chatAddr: address(0xD021),
            joinSecret: address(0xD030),
            joinExpiry: block.timestamp + 3600,
            wl: address(0xD040),
            canisterId: 123456,
            isSubZone: 1,
            chatPolicy: 2,
            callToken: keccak256("test-canister-token")
        });

        vm.prank(ownerAddr);
        DriveV159Layout(proxy).seedDriveState(s);
        // Clear historyStart and all seeded intervals AFTER seeding because DriveV159Layout reuses HEAD RoleGroup._add().
        address[] memory tracked = new address[](4);
        tracked[0] = ownerAddr;
        tracked[1] = s.admin;
        tracked[2] = s.member;
        tracked[3] = s.reader;
        _clearMembershipHistory(proxy, tracked);
        for (uint256 i = 0; i < tracked.length; i++) {
            Assert.equal(
                uint256(vm.load(proxy, _historyLenSlot(tracked[i]))), uint256(0), "seeded history intervals cleared"
            );
        }

        // Advance time so assertions prove MembershipHistory backfills at the post-upgrade timestamp.
        vm.warp(block.timestamp + 1000);

        vm.prank(ownerAddr);
        factory.Upgrade(salt, address(driveV162Impl));

        Drive post = Drive(proxy);
        Assert.equal(post.Version(), int256(162), "upgraded Drive version is 162");
        Assert.equal(post.Type(), "Drive", "type is Drive");
        Assert.equal(post.owner(), ownerAddr, "owner preserved");
        Assert.equal(post.Password(), s.pwd, "password_address preserved");
        Assert.equal(post.Nonce(), uint256(42), "password_nonce preserved");

        vm.startPrank(ownerAddr);
        Assert.equal(post.MembershipHistoryStart(), uint256(0), "history not started until write/Ensure");
        Assert.equal(post.Name(), "drive-legacytest", "bns_name preserved");
        Assert.equal(post.Role(ownerAddr), RoleType.Owner, "owner role preserved");
        Assert.equal(post.Role(s.admin), RoleType.Admin, "admin role preserved");
        Assert.equal(post.Role(s.member), RoleType.Member, "member role preserved");
        Assert.equal(post.Role(s.reader), RoleType.Reader, "reader role preserved");
        Assert.equal(post.RoleWithCallToken(s.callToken, s.admin), RoleType.Admin, "canister call token preserved");
        Assert.equal(post.GetCanisterCallToken(), s.callToken, "GetCanisterCallToken preserved");
        Assert.equal(post.ZoneAvailabilityCanister(), uint256(123456), "ZoneAvailabilityCanister preserved");
        Assert.equal(post.IsSubZone(), uint256(1), "IsSubZone preserved");
        Assert.equal(post.ChatPolicy(), uint256(2), "ChatPolicy preserved");

        address[] memory chats = post.Chats();
        Assert.equal(chats.length, 1, "chats preserved");
        Assert.equal(chats[0], s.chatAddr, "chat address preserved");
        Assert.equal(post.Chat(s.chatKey), s.chatAddr, "chat_contracts mapping preserved");

        address[] memory jcs = post.JoinCodes();
        Assert.equal(jcs.length, 1, "join_code_set preserved");
        Assert.equal(jcs[0], s.joinSecret, "join secret preserved");
        Drive.JoinCodeInfo memory jc = post.JoinCode(s.joinSecret);
        Assert.equal(jc.nonce, uint256(7), "join code nonce preserved");
        Assert.equal(jc.expiry_count, uint256(3), "join code expiry_count preserved");
        Assert.equal(jc.target_role, RoleType.Member, "join code target_role preserved");

        address[] memory wls = post.Whitelist();
        Assert.equal(wls.length, 1, "whitelist preserved");
        Assert.equal(wls[0], s.wl, "whitelist entry preserved");

        _verifyDriveHistoryAfterUpgrade(post, s.admin, s.member, s.reader);
    }
}
