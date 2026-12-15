// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {IdentityRegistry} from "../src/IdentityRegistry.sol";

contract IdentityRegistryTest is Test {
    IdentityRegistry internal registry;
    address internal admin = makeAddr("admin");
    address internal agent = makeAddr("agent");
    address internal alice = makeAddr("alice");
    address internal outsider = makeAddr("outsider");

    uint16 internal constant CANADA = 124;
    uint16 internal constant GERMANY = 276;

    function setUp() public {
        vm.warp(1_700_000_000);
        registry = new IdentityRegistry(admin);
        bytes32 agentRole = registry.AGENT_ROLE();
        vm.prank(admin);
        registry.grantRole(agentRole, agent);
    }

    function test_AgentRegistersAnInvestor() public {
        uint64 expiry = uint64(block.timestamp + 30 days);
        vm.expectEmit(true, false, false, true, address(registry));
        emit IdentityRegistry.IdentityRegistered(alice, CANADA, expiry);
        vm.prank(agent);
        registry.registerIdentity(alice, CANADA, expiry);

        assertTrue(registry.isVerified(alice));
        assertEq(registry.countryOf(alice), CANADA);
        assertEq(registry.investorCount(), 1);
        IdentityRegistry.Identity memory id = registry.identityOf(alice);
        assertEq(id.expiresAt, expiry);
        assertEq(id.verifiedAt, block.timestamp);
    }

    function test_RenewingDoesNotDoubleCount() public {
        vm.startPrank(agent);
        registry.registerIdentity(alice, CANADA, uint64(block.timestamp + 1 days));
        registry.registerIdentity(alice, GERMANY, uint64(block.timestamp + 60 days));
        vm.stopPrank();

        assertEq(registry.investorCount(), 1);
        assertEq(registry.countryOf(alice), GERMANY);
    }

    function test_VerificationExpires() public {
        uint64 expiry = uint64(block.timestamp + 30 days);
        vm.prank(agent);
        registry.registerIdentity(alice, CANADA, expiry);

        vm.warp(expiry);
        assertTrue(registry.isVerified(alice));
        vm.warp(expiry + 1);
        assertFalse(registry.isVerified(alice));
    }

    function test_RevokeRemovesVerification() public {
        vm.startPrank(agent);
        registry.registerIdentity(alice, CANADA, uint64(block.timestamp + 30 days));
        registry.revokeIdentity(alice);
        vm.stopPrank();

        assertFalse(registry.isVerified(alice));
        assertEq(registry.countryOf(alice), 0);
        assertEq(registry.investorCount(), 0);
    }

    function test_RevertWhen_RevokingUnknownInvestor() public {
        vm.prank(agent);
        vm.expectRevert(abi.encodeWithSelector(IdentityRegistry.NotRegistered.selector, alice));
        registry.revokeIdentity(alice);
    }

    function test_RevertWhen_InputsAreInvalid() public {
        vm.startPrank(agent);
        vm.expectRevert(IdentityRegistry.ZeroAddress.selector);
        registry.registerIdentity(address(0), CANADA, uint64(block.timestamp + 1));
        vm.expectRevert(IdentityRegistry.InvalidCountry.selector);
        registry.registerIdentity(alice, 0, uint64(block.timestamp + 1));
        vm.expectRevert(abi.encodeWithSelector(IdentityRegistry.ExpiryInPast.selector, uint64(block.timestamp)));
        registry.registerIdentity(alice, CANADA, uint64(block.timestamp));
        vm.stopPrank();
    }

    function test_OnlyAgentsManageIdentities() public {
        bytes32 agentRole = registry.AGENT_ROLE();
        vm.startPrank(outsider);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, agentRole)
        );
        registry.registerIdentity(alice, CANADA, uint64(block.timestamp + 1 days));
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, agentRole)
        );
        registry.revokeIdentity(alice);
        vm.stopPrank();
    }

    function test_AdminBlocksCountries() public {
        vm.prank(admin);
        registry.setCountryBlocked(GERMANY, true);
        assertTrue(registry.isCountryBlocked(GERMANY));
        assertFalse(registry.isCountryBlocked(CANADA));

        vm.prank(admin);
        registry.setCountryBlocked(GERMANY, false);
        assertFalse(registry.isCountryBlocked(GERMANY));
    }

    function test_OnlyAdminBlocksCountries() public {
        bytes32 adminRole = registry.DEFAULT_ADMIN_ROLE();
        vm.prank(agent);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, agent, adminRole)
        );
        registry.setCountryBlocked(GERMANY, true);
    }

    function test_RevertWhen_AdminIsZero() public {
        vm.expectRevert(IdentityRegistry.ZeroAddress.selector);
        new IdentityRegistry(address(0));
    }
}
