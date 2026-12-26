// SPDX-License-Identifier: DIODE
pragma solidity ^0.8.20;

import "../contracts/DiodeNodeRegistry.sol";
import "../contracts/DiodeToken.sol";
import "../contracts/Proxy.sol";
import "./forge-std/Test.sol";

/// @notice Exposes storage slot numbers for layout regression tests (proxy upgrades).
contract DiodeNodeRegistryStorageHarness is DiodeNodeRegistry {
    constructor(address _foundation, address _token) DiodeNodeRegistry(_foundation, _token) {}

    function slotMinimumStake() external pure returns (uint256 s) {
        assembly {
            s := minimumStake.slot
        }
    }

    function slotNodes() external pure returns (uint256 s) {
        assembly {
            s := nodes.slot
        }
    }

    function slotNodesSet() external pure returns (uint256 s) {
        assembly {
            s := nodesSet.slot
        }
    }
}

/// @dev Minimal v104-compatible mock for testing proxy upgrades from v104 -> v105.
contract DiodeNodeRegistryV104Mock is Initializable, ChangeTracker {
    using SafeMath for uint256;
    using SafeERC20 for IERC20;
    using Set for Set.Data;

    address public immutable Foundation;
    IERC20 public immutable Token;
    uint256 public minimumStake;

    struct Node {
        address accountant;
        address nodeAddress;
        uint256 stake;
    }

    mapping(address => Node) public nodes;
    Set.Data nodesSet;

    constructor(address _foundation, address _token) initializer {
        Foundation = _foundation;
        Token = IERC20(_token);
    }

    function initialize() public initializer {
        require(msg.sender == Foundation, "Only the foundation can initialize");
        minimumStake = 0 ether;
    }

    function registerNode(address _nodeAddress, address _accountant, uint256 _stake) public {
        require(msg.sender == _nodeAddress, "Only the node itself can register");
        Node storage node = nodes[_nodeAddress];
        if (_stake > 0) {
            Token.safeTransferFrom(msg.sender, address(this), _stake);
            node.stake = node.stake.add(_stake);
        }
        node.accountant = _accountant;
        node.nodeAddress = _nodeAddress;
        nodesSet.Add(_nodeAddress);
        update_change_tracker();
    }

    function version() public pure returns (uint256) {
        return 104;
    }
}

contract DiodeNodeRegistryTest is Test {
    address internal foundation = address(0xF00D);
    address internal other = address(0xBEEF);

    DiodeToken internal token;
    DiodeNodeRegistry internal registry;
    DiodeNodeRegistryStorageHarness internal harness;

    function setUp() public {
        token = new DiodeToken(foundation, foundation, true);
        DiodeNodeRegistry impl = new DiodeNodeRegistry(foundation, address(token));
        Proxy proxy = new Proxy(address(impl), foundation);
        registry = DiodeNodeRegistry(address(proxy));

        vm.prank(foundation);
        registry.initialize();

        harness = new DiodeNodeRegistryStorageHarness(foundation, address(token));
    }

    function testStorageLayout_matchesV104Slots() public view {
        assertEq(harness.slotMinimumStake(), 51);
        assertEq(harness.slotNodes(), 52);
        assertEq(harness.slotNodesSet(), 53);
    }

    function testVersion_is105() public view {
        assertEq(registry.version(), 105);
    }

    function testRegisterAndUnstakeNode() public {
        address nodeAddr = address(0x1001);
        address accountant = address(0x2001);

        vm.prank(foundation);
        token.mint(nodeAddr, 50 ether);

        vm.startPrank(nodeAddr);
        token.approve(address(registry), 50 ether);
        registry.registerNode(nodeAddr, accountant, 50 ether);
        vm.stopPrank();

        (address acc, address nAddr, uint256 stake) = registry.nodes(nodeAddr);
        assertEq(acc, accountant);
        assertEq(nAddr, nodeAddr);
        assertEq(stake, 50 ether);

        address[] memory all = registry.getNodes();
        assertEq(all.length, 1);
        assertEq(all[0], nodeAddr);

        address[] memory above = registry.getNodesAbove(10 ether);
        assertEq(above.length, 1);
        assertEq(above[0], nodeAddr);

        vm.prank(accountant);
        registry.unstakeNode(nodeAddr);
        assertEq(token.balanceOf(accountant), 50 ether);
        (,, uint256 afterStake) = registry.nodes(nodeAddr);
        assertEq(afterStake, 0);
    }

    function testMigrateNodes_accessControlAndValidation() public {
        address[] memory nodesArr = new address[](1);
        address[] memory accArr = new address[](1);
        uint256[] memory stakesArr = new uint256[](1);
        nodesArr[0] = address(0x1001);
        accArr[0] = address(0x2001);
        stakesArr[0] = 10 ether;

        // Non-foundation reverts (Proxy.sol strips revert data)
        vm.prank(other);
        vm.expectRevert();
        registry.migrateNodes(nodesArr, accArr, stakesArr);

        // Array length mismatch
        uint256[] memory badStakes = new uint256[](2);
        vm.prank(foundation);
        vm.expectRevert();
        registry.migrateNodes(nodesArr, accArr, badStakes);

        // Zero node address
        nodesArr[0] = address(0);
        vm.prank(foundation);
        vm.expectRevert();
        registry.migrateNodes(nodesArr, accArr, stakesArr);

        // Zero stake
        nodesArr[0] = address(0x1001);
        stakesArr[0] = 0;
        vm.prank(foundation);
        vm.expectRevert();
        registry.migrateNodes(nodesArr, accArr, stakesArr);

        // Duplicate in same batch
        address[] memory dupNodes = new address[](2);
        address[] memory dupAccs = new address[](2);
        uint256[] memory dupStakes = new uint256[](2);
        dupNodes[0] = address(0x1001);
        dupNodes[1] = address(0x1001);
        dupAccs[0] = address(0x2001);
        dupAccs[1] = address(0x2002);
        dupStakes[0] = 10 ether;
        dupStakes[1] = 20 ether;

        vm.startPrank(foundation);
        token.mint(foundation, 30 ether);
        token.approve(address(registry), 30 ether);
        vm.expectRevert();
        registry.migrateNodes(dupNodes, dupAccs, dupStakes);
        vm.stopPrank();

        // Duplicate across calls
        stakesArr[0] = 10 ether;
        vm.startPrank(foundation);
        registry.migrateNodes(nodesArr, accArr, stakesArr);
        vm.expectRevert();
        registry.migrateNodes(nodesArr, accArr, stakesArr);
        vm.stopPrank();
    }

    function testMigrateNodes_mixedAccountantsAndUnstake() public {
        address[] memory nodesArr = new address[](3);
        address[] memory accArr = new address[](3);
        uint256[] memory stakesArr = new uint256[](3);

        nodesArr[0] = address(0x1001);
        accArr[0] = address(0x2001);
        stakesArr[0] = 100 ether;

        nodesArr[1] = address(0x1002);
        accArr[1] = address(0);
        stakesArr[1] = 10 ether;

        nodesArr[2] = address(0x1003);
        accArr[2] = address(0);
        stakesArr[2] = 0.5 ether;

        uint256 beforeTracker = registry.change_tracker();
        vm.roll(block.number + 5);

        vm.startPrank(foundation);
        token.mint(foundation, 110.5 ether);
        token.approve(address(registry), 110.5 ether);
        registry.migrateNodes(nodesArr, accArr, stakesArr);
        vm.stopPrank();

        assertEq(token.balanceOf(address(registry)), 110.5 ether);
        assertEq(registry.change_tracker(), block.number);
        assertGt(registry.change_tracker(), beforeTracker);

        // Verify stored fields
        {
            (address a0, address n0, uint256 s0) = registry.nodes(address(0x1001));
            assertEq(a0, address(0x2001));
            assertEq(n0, address(0x1001));
            assertEq(s0, 100 ether);

            (address a1, address n1, uint256 s1) = registry.nodes(address(0x1002));
            assertEq(a1, address(0));
            assertEq(n1, address(0x1002));
            assertEq(s1, 10 ether);
        }

        assertEq(registry.getNodes().length, 3);
        {
            address[] memory above = registry.getNodesAbove(1 ether);
            assertEq(above.length, 2);
            assertEq(above[0], address(0x1001));
            assertEq(above[1], address(0x1002));
        }

        // Non-zero accountant can unstake directly
        vm.prank(address(0x2001));
        registry.unstakeNode(address(0x1001));
        assertEq(token.balanceOf(address(0x2001)), 100 ether);

        // Zero accountant cannot unstake directly (Proxy.sol strips revert data)
        vm.prank(address(0x1002));
        vm.expectRevert();
        registry.unstakeNode(address(0x1002));

        // Node sets accountant via registerNode(node, newAcc, 0), then unstakes
        vm.startPrank(address(0x1002));
        registry.registerNode(address(0x1002), address(0x2002), 0);
        registry.unstakeNode(address(0x1002));
        vm.stopPrank();
        assertEq(token.balanceOf(address(0x2002)), 10 ether);
    }

    function testMigrateNodes_proxyUpgradePreservesState() public {
        DiodeNodeRegistryV104Mock v104 = new DiodeNodeRegistryV104Mock(foundation, address(token));
        Proxy proxy = new Proxy(address(v104), foundation);
        DiodeNodeRegistryV104Mock reg104 = DiodeNodeRegistryV104Mock(address(proxy));

        vm.prank(foundation);
        reg104.initialize();
        assertEq(reg104.version(), 104);

        address existingNode = address(0x3001);
        address existingAcc = address(0x4001);
        vm.prank(foundation);
        token.mint(existingNode, 15 ether);
        vm.startPrank(existingNode);
        token.approve(address(proxy), 15 ether);
        reg104.registerNode(existingNode, existingAcc, 15 ether);
        vm.stopPrank();

        // Upgrade proxy to v105
        DiodeNodeRegistry v105 = new DiodeNodeRegistry(foundation, address(token));
        vm.prank(foundation);
        proxy._proxy_set_target(address(v105));

        DiodeNodeRegistry reg105 = DiodeNodeRegistry(address(proxy));
        assertEq(reg105.version(), 105);
        (address a, address n, uint256 s) = reg105.nodes(existingNode);
        assertEq(a, existingAcc);
        assertEq(n, existingNode);
        assertEq(s, 15 ether);

        // Migrate another node alongside existing node
        address[] memory nodesArr = new address[](1);
        address[] memory accArr = new address[](1);
        uint256[] memory stakesArr = new uint256[](1);
        nodesArr[0] = address(0x3002);
        accArr[0] = address(0x4002);
        stakesArr[0] = 25 ether;

        vm.startPrank(foundation);
        token.mint(foundation, 25 ether);
        token.approve(address(proxy), 25 ether);
        reg105.migrateNodes(nodesArr, accArr, stakesArr);
        vm.stopPrank();

        assertEq(reg105.getNodes().length, 2);
        assertEq(token.balanceOf(address(proxy)), 40 ether);
    }

    function testMigrateNodes_batchOf81NodesGas() public {
        uint256 n = 81;
        address[] memory nodesArr = new address[](n);
        address[] memory accArr = new address[](n);
        uint256[] memory stakesArr = new uint256[](n);
        uint256 total = 0;

        for (uint256 i = 0; i < n; i++) {
            nodesArr[i] = address(uint160(0x10000 + i));
            accArr[i] = (i % 4 == 0) ? address(uint160(0x20000 + i)) : address(0);
            stakesArr[i] = 10 ether;
            total += 10 ether;
        }

        vm.startPrank(foundation);
        token.mint(foundation, total);
        token.approve(address(registry), total);
        uint256 gasBefore = gasleft();
        registry.migrateNodes(nodesArr, accArr, stakesArr);
        uint256 gasUsed = gasBefore - gasleft();
        vm.stopPrank();

        assertEq(registry.getNodes().length, n);
        assertEq(registry.getNodesAbove(1 ether).length, n);
        assertEq(token.balanceOf(address(registry)), total);
        // Base block gas limit is tens of millions; 81-node batch should stay well under 15M.
        assertLt(gasUsed, 15_000_000);
        emit log_named_uint("migrateNodes(81) gas", gasUsed);
    }

    function testMigrateNodes_emptyBatchNoOp() public {
        address[] memory nodesArr = new address[](0);
        address[] memory accArr = new address[](0);
        uint256[] memory stakesArr = new uint256[](0);

        vm.prank(foundation);
        registry.migrateNodes(nodesArr, accArr, stakesArr);
        assertEq(registry.getNodes().length, 0);
        assertEq(token.balanceOf(address(registry)), 0);
    }
}
