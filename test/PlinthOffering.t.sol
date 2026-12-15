// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {IdentityRegistry} from "../src/IdentityRegistry.sol";
import {PlinthToken} from "../src/PlinthToken.sol";
import {PlinthOffering} from "../src/PlinthOffering.sol";
import {TestUSD} from "./mocks/TestUSD.sol";

contract PlinthOfferingTest is Test {
    bytes32 internal constant PERMIT_TYPEHASH =
        keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");

    IdentityRegistry internal registry;
    PlinthToken internal token;
    PlinthOffering internal offering;
    TestUSD internal usd;

    address internal owner = makeAddr("owner");
    address internal treasury = makeAddr("treasury");
    address internal bob = makeAddr("bob");
    address internal outsider = makeAddr("outsider");
    address internal alice;
    uint256 internal aliceKey;

    uint256 internal constant PRICE = 5e6; // 5 cUSD per share
    uint256 internal constant FOR_SALE = 8_000;

    function setUp() public {
        vm.warp(1_700_000_000);
        (alice, aliceKey) = makeAddrAndKey("alice");

        usd = new TestUSD(address(this), 1_000_000_000e6);
        registry = new IdentityRegistry(address(this));
        token = new PlinthToken("Elm Court Shares", "ELM", registry, usd, 10_000, address(this));
        token.setLimits(1_000, 2_000, 5 minutes);
        token.setLimitExempt(treasury, true);

        offering = _newOffering(FOR_SALE, uint64(block.timestamp), uint64(block.timestamp + 365 days));
        token.grantRole(token.MINTER_ROLE(), address(offering));

        registry.registerIdentity(alice, 124, uint64(block.timestamp + 30 days));
        registry.registerIdentity(bob, 840, uint64(block.timestamp + 30 days));
        usd.transfer(alice, 10_000e6);
        usd.transfer(bob, 10_000e6);
        usd.transfer(outsider, 10_000e6);
    }

    function _newOffering(uint256 forSale, uint64 start, uint64 end) internal returns (PlinthOffering) {
        return new PlinthOffering(token, usd, treasury, PRICE, forSale, 1, start, end, owner);
    }

    function _buyAs(address buyer, uint256 amount) internal {
        vm.startPrank(buyer);
        usd.approve(address(offering), offering.cost(amount));
        offering.buy(amount);
        vm.stopPrank();
    }

    // ------------------------------------------------------------------

    function test_BuyMintsSharesAndPaysTheTreasury() public {
        vm.startPrank(alice);
        usd.approve(address(offering), 100e6);
        vm.expectEmit(true, false, false, true, address(offering));
        emit PlinthOffering.Purchased(alice, 20, 100e6);
        offering.buy(20);
        vm.stopPrank();

        assertEq(token.balanceOf(alice), 20);
        assertEq(usd.balanceOf(treasury), 100e6);
        assertEq(usd.balanceOf(address(offering)), 0);
        assertEq(offering.sharesSold(), 20);
        assertEq(offering.raised(), 100e6);
        assertEq(offering.available(), FOR_SALE - 20);
        assertEq(offering.purchasedBy(alice), 20);
        assertEq(offering.buyerCount(), 1);
    }

    function test_BuyWithPermitInOneTransaction() public {
        uint256 deadline = block.timestamp + 10 minutes;
        bytes32 structHash =
            keccak256(abi.encode(PERMIT_TYPEHASH, alice, address(offering), 100e6, usd.nonces(alice), deadline));
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(aliceKey, keccak256(abi.encodePacked("\x19\x01", usd.DOMAIN_SEPARATOR(), structHash)));

        vm.prank(alice);
        offering.buyWithPermit(20, deadline, v, r, s);

        assertEq(token.balanceOf(alice), 20);
        assertEq(usd.allowance(alice, address(offering)), 0);
    }

    function test_FrontRunPermitCannotBlockThePurchase() public {
        uint256 deadline = block.timestamp + 10 minutes;
        bytes32 structHash =
            keccak256(abi.encode(PERMIT_TYPEHASH, alice, address(offering), 100e6, usd.nonces(alice), deadline));
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(aliceKey, keccak256(abi.encodePacked("\x19\x01", usd.DOMAIN_SEPARATOR(), structHash)));

        vm.prank(bob);
        usd.permit(alice, address(offering), 100e6, deadline, v, r, s);

        vm.prank(alice);
        offering.buyWithPermit(20, deadline, v, r, s);
        assertEq(token.balanceOf(alice), 20);
    }

    function test_RepeatBuyersAreCountedOnce() public {
        _buyAs(alice, 10);
        _buyAs(alice, 10);
        _buyAs(bob, 5);
        assertEq(offering.buyerCount(), 2);
        assertEq(offering.purchasedBy(alice), 20);
    }

    function test_PurchasedSharesAreLockedUp() public {
        _buyAs(alice, 10);
        assertEq(token.detectTransferRestriction(alice, bob, 1), token.SHARES_LOCKED());
    }

    function test_RevertWhen_BuyerHasNoKyc() public {
        vm.startPrank(outsider);
        usd.approve(address(offering), 100e6);
        vm.expectRevert(abi.encodeWithSelector(PlinthOffering.NotEligible.selector, uint8(3)));
        offering.buy(20);
        vm.stopPrank();
        assertEq(usd.balanceOf(treasury), 0);
    }

    function test_RevertWhen_PurchaseExceedsThePerInvestorLimit() public {
        _buyAs(alice, 1_000);
        vm.startPrank(alice);
        usd.approve(address(offering), PRICE);
        vm.expectRevert(abi.encodeWithSelector(PlinthOffering.NotEligible.selector, uint8(7)));
        offering.buy(1);
        vm.stopPrank();
    }

    function test_RevertWhen_BelowMinimum() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(PlinthOffering.BelowMinimum.selector, 1));
        offering.buy(0);
    }

    function test_RevertWhen_SoldOut() public {
        PlinthOffering small = _newOffering(10, uint64(block.timestamp), uint64(block.timestamp + 1 days));
        token.grantRole(token.MINTER_ROLE(), address(small));

        vm.startPrank(alice);
        usd.approve(address(small), 100e6);
        vm.expectRevert(abi.encodeWithSelector(PlinthOffering.SoldOut.selector, 10));
        small.buy(11);
        small.buy(10);
        vm.stopPrank();
        assertFalse(small.isOpen());
    }

    function test_SaleWindow() public {
        PlinthOffering later = _newOffering(100, uint64(block.timestamp + 1 days), uint64(block.timestamp + 2 days));
        token.grantRole(token.MINTER_ROLE(), address(later));

        vm.startPrank(alice);
        usd.approve(address(later), 100e6);
        assertFalse(later.isOpen());
        vm.expectRevert(PlinthOffering.NotOpen.selector);
        later.buy(1);

        vm.warp(block.timestamp + 1 days);
        assertTrue(later.isOpen());
        later.buy(1);

        vm.warp(block.timestamp + 1 days + 1);
        vm.expectRevert(PlinthOffering.NotOpen.selector);
        later.buy(1);
        vm.stopPrank();
    }

    function test_OwnerCanPauseTheSale() public {
        vm.prank(owner);
        offering.pause();

        vm.startPrank(alice);
        usd.approve(address(offering), 100e6);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        offering.buy(1);
        vm.stopPrank();

        vm.prank(owner);
        offering.unpause();
        _buyAs(alice, 1);
    }

    function test_RevertWhen_OfferingIsNotAMinter() public {
        PlinthOffering rogue = _newOffering(100, uint64(block.timestamp), uint64(block.timestamp + 1 days));
        bytes32 minterRole = token.MINTER_ROLE();

        vm.startPrank(alice);
        usd.approve(address(rogue), 5e6);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, address(rogue), minterRole)
        );
        rogue.buy(1);
        vm.stopPrank();
    }

    function test_EligibilityExplainsWhyABuyerCantBuy() public view {
        assertEq(offering.eligibility(alice, 10), 0);
        assertEq(offering.eligibility(outsider, 10), 3);
        assertEq(offering.eligibility(alice, 1_001), 7);
    }

    function test_RevertWhen_ConfigIsInvalid() public {
        vm.expectRevert(PlinthOffering.InvalidConfig.selector);
        new PlinthOffering(token, usd, treasury, 0, 100, 1, 1, 2, owner);
        vm.expectRevert(PlinthOffering.InvalidConfig.selector);
        new PlinthOffering(token, usd, treasury, PRICE, 100, 1, 2, 2, owner);
        vm.expectRevert(PlinthOffering.ZeroAddress.selector);
        new PlinthOffering(token, usd, address(0), PRICE, 100, 1, 1, 2, owner);
    }

    function testFuzz_CostAndProceedsMatch(uint256 amount) public {
        amount = bound(amount, 1, 1_000);
        _buyAs(alice, amount);
        assertEq(usd.balanceOf(treasury), amount * PRICE);
        assertEq(token.balanceOf(alice), amount);
        assertEq(offering.raised(), offering.cost(amount));
    }
}
