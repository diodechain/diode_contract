// SPDX-License-Identifier: DIODE
pragma solidity ^0.8.20;
pragma experimental ABIEncoderV2;

import "./Assert.sol";
import "./CallForwarder.sol";
import "../contracts/DiodeRegistryLight.sol";
import "../contracts/DiodeToken.sol";
import "../contracts/FleetContract.sol";
import "../contracts/deps/Utils.sol";

import "./forge-std/Test.sol";

contract DiodeRegistryLightTest is Test {
    DiodeRegistryLight reg;
    DiodeToken diode;
    address foundation;
    CallForwarder foundation_cf;
    DiodeToken foundation_token;
    FleetContract fleet1;
    FleetContract fleet2;
    CallForwarder relay1;
    CallForwarder relay2;

    constructor() {
        relay1 = new CallForwarder(address(0));
        relay2 = new CallForwarder(address(0));
        foundation_cf = new CallForwarder(address(0));
        foundation = address(foundation_cf);
        diode = new DiodeToken(foundation, foundation, true);
        foundation_cf.__updateTarget(address(diode));
        foundation_token = DiodeToken(foundation);
        reg = new DiodeRegistryLight(foundation, diode);

        fleet1 = new FleetContract(address(this), address(this));
        fleet2 = new FleetContract(address(this), address(this));

        // Initializing fleet1 with some stake
        uint256 amount = 100000;
        foundation_token.mint(address(this), amount);
        assertEq(diode.balanceOf(address(this)), amount);

        diode.approve(address(reg), amount);
    }

    function testUnstake() public {
        uint256 amount = 100000;
        reg.ContractStake(fleet1, amount);

        assertEq(diode.balanceOf(address(reg)), amount);
        assertEq(diode.balanceOf(address(diode)), 0);

        DiodeRegistryLight.FleetStat memory f = reg.GetFleet(fleet1);
        assertEq(f.currentBalance, amount);

        reg.ContractUnstake(fleet1, amount);
        f = reg.GetFleet(fleet1);
        assertEq(f.currentBalance, amount);
        assertEq(f.withdrawRequestSize, amount);
        assertEq(f.withdrawableBalance, 0);
        uint256 epoch = f.currentEpoch;

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.EndEpochForAllFleets();

        f = reg.GetFleet(fleet1);
        assertEq(f.currentEpoch, epoch + 1, "nextEpoch");
        assertEq(f.currentBalance, 0, "currentBalance==0");
        assertEq(f.withdrawRequestSize, 0, "withdrawRequestSize==0");
        assertEq(f.withdrawableBalance, amount, "withdrawableBalance==amount");
    }

    function testReward_100k() public {
        (address alice, uint256 alicePk) = makeAddrAndKey("alice");
        uint256 amount = 100000;
        reg.ContractStake(fleet1, amount);
        uint256 epoch = block.timestamp / reg.SecondsPerEpoch();
        uint256 totalConnections = 3;
        uint256 totalBytes = 5;
        vm.roll(block.number + 2);

        bytes32[] memory ticket = new bytes32[](7);
        ticket[0] = bytes32(block.chainid);
        ticket[1] = bytes32(epoch);
        ticket[2] = Utils.addressToBytes32(address(fleet1));
        ticket[3] = Utils.addressToBytes32(address(relay1));
        ticket[4] = bytes32(totalConnections);
        ticket[5] = bytes32(totalBytes);
        ticket[6] = "fake";

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePk, Utils.bytes32Hash(ticket));

        bytes32[3] memory sig = [r, s, bytes32(uint256(v))];
        fleet1.SetDeviceAllowlist(alice, true);

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.SubmitTicket(epoch, fleet1, address(relay1), totalConnections, totalBytes, ticket[6], sig);

        DiodeRegistryLight.FleetStat memory f = reg.GetFleet(fleet1);
        assertEq(f.score, 3077, "prev fleetScore==3077");
        assertEq(f.currentBalance, amount, "currentBalance==amount");
        assertEq(f.withdrawRequestSize, 0, "withdrawRequestSize==0");

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.EndEpochForAllFleets();

        f = reg.GetFleet(fleet1);
        uint256 expectedReward = amount / 100;
        uint256 expectedTax = expectedReward / 100;

        assertEq(f.score, 0, "fleetScore==0");
        assertEq(f.currentBalance, amount - expectedReward, "currentBalance==0");
        assertEq(reg.foundationWithdrawableBalance(), expectedTax, "foundationWithdrawableBalance==10");
        assertEq(reg.RelayRewards(address(relay1)), expectedReward - expectedTax, "RelayRewards==1000");

        reg.FoundationWithdraw();
        reg.RelayWithdraw(address(relay1));

        assertEq(reg.foundationWithdrawableBalance(), 0, "foundationWithdrawableBalance==0");
        assertEq(reg.RelayRewards(address(relay1)), 0, "RelayRewards==0");

        assertEq(diode.balanceOf(address(relay1)), expectedReward - expectedTax);
        assertEq(diode.balanceOf(foundation), expectedTax);
        assertEq(diode.balanceOf(address(reg)), amount - expectedReward);
    }

    function testReward_1k() public {
        (address alice, uint256 alicePk) = makeAddrAndKey("alice");
        uint256 amount = 1000;
        reg.ContractStake(fleet1, amount);
        uint256 epoch = block.timestamp / reg.SecondsPerEpoch();
        uint256 totalConnections = 3;
        uint256 totalBytes = 5;
        vm.roll(block.number + 2);

        bytes32[] memory ticket = new bytes32[](7);
        ticket[0] = bytes32(block.chainid);
        ticket[1] = bytes32(epoch);
        ticket[2] = Utils.addressToBytes32(address(fleet1));
        ticket[3] = Utils.addressToBytes32(address(relay1));
        ticket[4] = bytes32(totalConnections);
        ticket[5] = bytes32(totalBytes);
        ticket[6] = "fake";

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePk, Utils.bytes32Hash(ticket));

        bytes32[3] memory sig = [r, s, bytes32(uint256(v))];

        fleet1.SetDeviceAllowlist(alice, true);

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.SubmitTicket(epoch, fleet1, address(relay1), totalConnections, totalBytes, ticket[6], sig);

        DiodeRegistryLight.FleetStat memory f = reg.GetFleet(fleet1);
        assertEq(f.score, 3077, "prev fleetScore==3077");
        assertEq(f.currentBalance, amount, "currentBalance==amount");
        assertEq(f.withdrawRequestSize, 0, "withdrawRequestSize==0");

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.EndEpochForAllFleets();

        f = reg.GetFleet(fleet1);
        uint256 expectedReward = amount / 100;
        uint256 expectedTax = expectedReward / 100;

        assertEq(f.score, 0, "fleetScore==0");
        assertEq(f.currentBalance, amount - expectedReward, "currentBalance==0");
        assertEq(reg.foundationWithdrawableBalance(), expectedTax, "foundationWithdrawableBalance==10");
        assertEq(reg.RelayRewards(address(relay1)), expectedReward - expectedTax, "RelayRewards==1000");

        reg.FoundationWithdraw();
        reg.RelayWithdraw(address(relay1));

        assertEq(reg.foundationWithdrawableBalance(), 0, "foundationWithdrawableBalance==0");
        assertEq(reg.RelayRewards(address(relay1)), 0, "RelayRewards==0");

        assertEq(diode.balanceOf(address(relay1)), expectedReward - expectedTax);
        assertEq(diode.balanceOf(foundation), expectedTax);
        assertEq(diode.balanceOf(address(reg)), amount - expectedReward);
    }

    function testReward_2_relays() public {
        (address alice, uint256 alicePk) = makeAddrAndKey("alice");
        // (address bob, uint256 bobPk) = makeAddrAndKey("bob");
        // Testing for rounding errors with 1001 divided by to relays
        uint256 amount = 1100;
        reg.ContractStake(fleet1, amount);
        uint256 epoch = block.timestamp / reg.SecondsPerEpoch();
        uint256 totalConnections = 3;
        uint256 totalBytes = 5;
        vm.roll(block.number + 2);

        bytes32[] memory ticket = new bytes32[](7);
        ticket[0] = bytes32(block.chainid);
        ticket[1] = bytes32(epoch);
        ticket[2] = Utils.addressToBytes32(address(fleet1));
        ticket[3] = Utils.addressToBytes32(address(relay1));
        ticket[4] = bytes32(totalConnections);
        ticket[5] = bytes32(totalBytes);
        ticket[6] = "fake";

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePk, Utils.bytes32Hash(ticket));

        bytes32[3] memory sig = [r, s, bytes32(uint256(v))];
        fleet1.SetDeviceAllowlist(alice, true);
        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.SubmitTicket(epoch, fleet1, address(relay1), totalConnections, totalBytes, ticket[6], sig);

        // Update the ticket for a different relay
        ticket[3] = Utils.addressToBytes32(address(relay2));
        (v, r, s) = vm.sign(alicePk, Utils.bytes32Hash(ticket));

        sig = [r, s, bytes32(uint256(v))];
        reg.SubmitTicket(epoch, fleet1, address(relay2), totalConnections, totalBytes, ticket[6], sig);

        // Check values
        DiodeRegistryLight.FleetStat memory f = reg.GetFleet(fleet1);
        assertEq(f.score, 6154, "prev fleetScore==6154");
        assertEq(f.currentBalance, amount, "currentBalance==amount");
        assertEq(f.withdrawRequestSize, 0, "withdrawRequestSize==0");

        // Finish epoch
        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.EndEpochForAllFleets();

        // Check rewards
        f = reg.GetFleet(fleet1);
        uint256 expectedReward = amount / (2 * 100);
        uint256 expectedTax = expectedReward / 100;

        assertEq(f.score, 0, "fleetScore==0");
        assertEq(f.currentBalance, amount - 2 * expectedReward - 1, "currentBalance==1089");
        assertEq(reg.foundationWithdrawableBalance(), 2 * expectedTax + 1, "foundationWithdrawableBalance==2");
        assertEq(reg.RelayRewards(address(relay1)), expectedReward - expectedTax, "RelayRewards==5");
        assertEq(reg.RelayRewards(address(relay2)), expectedReward - expectedTax, "RelayRewards==5");
        assertEq(
            diode.balanceOf(address(reg)),
            reg.RelayRewards(address(relay1)) + reg.RelayRewards(address(relay2)) + reg.foundationWithdrawableBalance()
                + f.currentBalance,
            "sum==amount"
        );

        reg.FoundationWithdraw();
        reg.RelayWithdraw(address(relay1));
        reg.RelayWithdraw(address(relay2));

        assertEq(reg.foundationWithdrawableBalance(), 0, "foundationWithdrawableBalance==0");
        assertEq(reg.RelayRewards(address(relay1)), 0, "relay1Rewards==0");
        assertEq(reg.RelayRewards(address(relay2)), 0, "relay2Rewards==0");

        assertEq(diode.balanceOf(address(relay1)), expectedReward - expectedTax, "relay1 got reward");
        assertEq(diode.balanceOf(address(relay2)), expectedReward - expectedTax, "relay2 got reward");
        assertEq(diode.balanceOf(foundation), 2 * expectedTax + 1, "Foundation got tax rounded up");
        assertEq(diode.balanceOf(foundation), 1, "Foundation got tax");
        assertEq(
            diode.balanceOf(address(reg)), amount - 2 * expectedReward - 1, "registry deducted rewards rounded down"
        );
    }

    function testReward_Overflow_Fix() public {
        (address alice, uint256 alicePk) = makeAddrAndKey("alice");
        uint256 amount = 1000 * 10 ** 18;
        foundation_token.mint(address(this), amount);
        diode.approve(address(reg), amount);
        reg.ContractStake(fleet1, amount);
        uint256 epoch = block.timestamp / reg.SecondsPerEpoch();
        uint256 totalConnections = 3;
        // Super large totalBytes to trigger overflow
        uint256 totalBytes = type(uint256).max / 10000;
        vm.roll(block.number + 2);

        bytes32[] memory ticket = new bytes32[](7);
        ticket[0] = bytes32(block.chainid);
        ticket[1] = bytes32(epoch);
        ticket[2] = Utils.addressToBytes32(address(fleet1));
        ticket[3] = Utils.addressToBytes32(address(relay1));
        ticket[4] = bytes32(totalConnections);
        ticket[5] = bytes32(totalBytes);
        ticket[6] = "fake";

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePk, Utils.bytes32Hash(ticket));

        bytes32[3] memory sig = [r, s, bytes32(uint256(v))];
        fleet1.SetDeviceAllowlist(alice, true);

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.SubmitTicket(epoch, fleet1, address(relay1), totalConnections, totalBytes, ticket[6], sig);

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        // This will revert with Panic(0x11) under the old code,
        // and silently wrap under unchecked arithmetic,
        // but must pay exact rewards with Math.mulDiv.
        reg.EndEpochForAllFleets();

        uint256 expectedReward = amount / 100;
        uint256 expectedTax = expectedReward / 100;
        assertEq(reg.RelayRewards(address(relay1)), expectedReward - expectedTax, "exact relay reward");
        assertEq(reg.foundationWithdrawableBalance(), expectedTax, "exact foundation tax");
    }

    function testEpochScopedHistoricalClientScore() public {
        (address alice, uint256 alicePk) = makeAddrAndKey("alice");
        address relay = address(relay1);
        reg.ContractStake(fleet1, 100_000);
        uint256 ticketEpoch = block.timestamp / reg.SecondsPerEpoch();
        vm.roll(block.number + 2);

        bytes32[] memory ticket = new bytes32[](7);
        ticket[0] = bytes32(block.chainid);
        ticket[1] = bytes32(ticketEpoch);
        ticket[2] = Utils.addressToBytes32(address(fleet1));
        ticket[3] = Utils.addressToBytes32(relay);
        ticket[4] = bytes32(uint256(3));
        ticket[5] = bytes32(uint256(5));
        ticket[6] = "fake";

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(alicePk, Utils.bytes32Hash(ticket));
        fleet1.SetDeviceAllowlist(alice, true);

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.SubmitTicket(ticketEpoch, fleet1, relay, 3, 5, ticket[6], [r, s, bytes32(uint256(v))]);

        uint256 activityEpoch = reg.currentEpoch();
        assertEq(reg.GetClientScoreForEpoch(fleet1, activityEpoch, relay, alice), 3077);

        vm.warp(block.timestamp + reg.SecondsPerEpoch() + 1);
        reg.EndEpochForAllFleets();

        assertEq(reg.GetFleet(fleet1).score, 0, "open score cleared after settle");
        assertEq(reg.GetClientScoreForEpoch(fleet1, activityEpoch, relay, alice), 3077);
        assertEq(reg.Version(), 114);
    }
}
