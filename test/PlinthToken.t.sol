// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {IdentityRegistry} from "../src/IdentityRegistry.sol";
import {PlinthToken} from "../src/PlinthToken.sol";
import {TestUSD} from "./mocks/TestUSD.sol";

contract PlinthTokenTest is Test {
    IdentityRegistry internal registry;
    PlinthToken internal token;
    TestUSD internal usd;

    address internal treasury = makeAddr("treasury");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");
    address internal outsider = makeAddr("outsider");

    uint16 internal constant CANADA = 124;
    uint16 internal constant GERMANY = 276;
    uint256 internal constant SUPPLY_CAP = 10_000;

    function setUp() public {
        vm.warp(1_700_000_000);
        usd = new TestUSD(address(this), 1_000_000_000e6);
        registry = new IdentityRegistry(address(this));
        token = new PlinthToken("Elm Court Shares", "ELM", registry, usd, SUPPLY_CAP, address(this));
        token.setLimits(1_000, 100, 0);
        token.setLimitExempt(treasury, true);

        _verify(treasury, CANADA);
        _verify(alice, CANADA);
        _verify(bob, CANADA);
        _verify(carol, GERMANY);

        token.mint(alice, 500);
        token.mint(bob, 300);
        usd.approve(address(token), type(uint256).max);
    }

    function _verify(address who, uint16 country) internal {
        registry.registerIdentity(who, country, uint64(block.timestamp + 365 days));
    }

    function _expectRestricted(uint8 code) internal {
        vm.expectRevert(abi.encodeWithSelector(PlinthToken.TransferRestricted.selector, code));
    }

    // ------------------------------------------------------------------
    // Basics
    // ------------------------------------------------------------------

    function test_Metadata() public view {
        assertEq(token.name(), "Elm Court Shares");
        assertEq(token.symbol(), "ELM");
        assertEq(token.decimals(), 0);
        assertEq(token.maxSupply(), SUPPLY_CAP);
        assertEq(address(token.identityRegistry()), address(registry));
        assertEq(address(token.payoutToken()), address(usd));
    }

    function test_TransferBetweenVerifiedInvestors() public {
        vm.prank(alice);
        token.transfer(bob, 100);
        assertEq(token.balanceOf(alice), 400);
        assertEq(token.balanceOf(bob), 400);
    }

    function test_RevertWhen_ConstructorInputsAreInvalid() public {
        vm.expectRevert(PlinthToken.ZeroAddress.selector);
        new PlinthToken("X", "X", IdentityRegistry(address(0)), usd, 1, address(this));
        vm.expectRevert(PlinthToken.ZeroAmount.selector);
        new PlinthToken("X", "X", registry, usd, 0, address(this));
    }

    // ------------------------------------------------------------------
    // Compliance rules (ERC-1404 codes)
    // ------------------------------------------------------------------

    function test_RevertWhen_RecipientHasNoKyc() public {
        assertEq(token.detectTransferRestriction(alice, outsider, 1), token.RECIPIENT_NOT_VERIFIED());
        vm.prank(alice);
        _expectRestricted(3);
        token.transfer(outsider, 1);
    }

    function test_RevertWhen_SenderKycWasRevoked() public {
        registry.revokeIdentity(alice);
        assertEq(token.detectTransferRestriction(alice, bob, 1), token.SENDER_NOT_VERIFIED());
        vm.prank(alice);
        _expectRestricted(2);
        token.transfer(bob, 1);
    }

    function test_ExpiredKycBlocksBothSides() public {
        vm.warp(block.timestamp + 366 days);
        assertEq(token.detectTransferRestriction(alice, bob, 1), token.SENDER_NOT_VERIFIED());
        _verify(alice, CANADA);
        assertEq(token.detectTransferRestriction(alice, bob, 1), token.RECIPIENT_NOT_VERIFIED());
    }

    function test_FrozenWalletsCannotSendOrReceive() public {
        token.setFrozen(bob, true);
        assertEq(token.detectTransferRestriction(bob, alice, 1), token.SENDER_FROZEN());
        assertEq(token.detectTransferRestriction(alice, bob, 1), token.RECIPIENT_FROZEN());

        vm.prank(alice);
        _expectRestricted(5);
        token.transfer(bob, 1);

        token.setFrozen(bob, false);
        vm.prank(alice);
        token.transfer(bob, 1);
    }

    function test_BlockedCountryCannotReceive() public {
        registry.setCountryBlocked(GERMANY, true);
        assertEq(token.detectTransferRestriction(alice, carol, 1), token.COUNTRY_BLOCKED());
        vm.prank(alice);
        _expectRestricted(6);
        token.transfer(carol, 1);
    }

    function test_PerInvestorLimit() public {
        token.mint(carol, 900);
        vm.prank(alice);
        _expectRestricted(7);
        token.transfer(carol, 101);

        vm.prank(alice);
        token.transfer(carol, 100); // exactly at the 1,000 limit
        assertEq(token.balanceOf(carol), 1_000);
    }

    function test_ExemptWalletIgnoresTheLimit() public {
        token.mint(treasury, 2_000);
        assertEq(token.balanceOf(treasury), 2_000);
    }

    function test_HolderLimit() public {
        token.setLimits(1_000, 2, 0); // alice and bob already hold
        assertEq(token.detectTransferRestriction(alice, carol, 1), token.HOLDER_LIMIT());
        vm.prank(alice);
        _expectRestricted(8);
        token.transfer(carol, 1);

        // Existing holders can still trade with each other.
        vm.prank(alice);
        token.transfer(bob, 1);

        // When a holder exits, a new one can come in.
        vm.prank(alice);
        token.transfer(bob, 499);
        vm.prank(bob);
        token.transfer(carol, 10);
        assertEq(token.holderCount(), 2);
    }

    function test_NewSharesAreLockedUp() public {
        token.setLimits(1_000, 100, 10 minutes);
        token.mint(carol, 50);
        assertEq(token.lockedUntil(carol), block.timestamp + 10 minutes);

        assertEq(token.detectTransferRestriction(carol, alice, 1), token.SHARES_LOCKED());
        vm.prank(carol);
        _expectRestricted(9);
        token.transfer(alice, 1);

        vm.warp(block.timestamp + 10 minutes);
        vm.prank(carol);
        token.transfer(alice, 1);
    }

    function test_InsufficientBalanceIsReported() public view {
        assertEq(token.detectTransferRestriction(bob, alice, 301), token.INSUFFICIENT_BALANCE());
    }

    function test_PauseStopsTransfersAndIssuance() public {
        token.pause();
        assertEq(token.detectTransferRestriction(alice, bob, 1), token.PAUSED());
        vm.prank(alice);
        _expectRestricted(1);
        token.transfer(bob, 1);
        _expectRestricted(1);
        token.mint(carol, 1);

        token.unpause();
        vm.prank(alice);
        token.transfer(bob, 1);
    }

    function test_TransferFromIsCheckedToo() public {
        vm.prank(alice);
        token.approve(bob, 10);
        vm.prank(bob);
        _expectRestricted(3);
        token.transferFrom(alice, outsider, 10);
    }

    function test_RestrictionMessages() public view {
        assertEq(token.messageForTransferRestriction(0), "No restriction");
        assertEq(token.messageForTransferRestriction(3), "Recipient has no valid KYC");
        assertEq(token.messageForTransferRestriction(7), "Recipient would exceed the per-investor limit");
        assertEq(token.messageForTransferRestriction(9), "Sender's shares are still in lockup");
        assertEq(token.messageForTransferRestriction(42), "Unknown restriction");
    }

    // ------------------------------------------------------------------
    // Issuance and legal actions
    // ------------------------------------------------------------------

    function test_RevertWhen_MintingToUnverifiedWallet() public {
        _expectRestricted(3);
        token.mint(outsider, 1);
    }

    function test_RevertWhen_MintingBeyondTheCap() public {
        token.mint(treasury, SUPPLY_CAP - 800);
        vm.expectRevert(abi.encodeWithSelector(PlinthToken.SupplyCapExceeded.selector, SUPPLY_CAP));
        token.mint(treasury, 1);
    }

    function test_ForcedTransferIgnoresFreezeAndLockup() public {
        token.setLimits(1_000, 100, 1 days);
        token.mint(carol, 50);
        token.setFrozen(carol, true);

        token.forcedTransfer(carol, alice, 50);
        assertEq(token.balanceOf(carol), 0);
        assertEq(token.balanceOf(alice), 550);
    }

    function test_RevertWhen_ForcedTransferToUnverifiedWallet() public {
        _expectRestricted(3);
        token.forcedTransfer(alice, outsider, 1);
    }

    function test_AgentBurnsSharesForRedemption() public {
        token.burn(bob, 300);
        assertEq(token.balanceOf(bob), 0);
        assertEq(token.totalSupply(), 500);
        assertEq(token.holderCount(), 1);
    }

    function test_AdminActionsNeedTheRightRole() public {
        bytes32 agentRole = token.AGENT_ROLE();
        bytes32 minterRole = token.MINTER_ROLE();
        bytes32 distributorRole = token.DISTRIBUTOR_ROLE();
        bytes32 adminRole = token.DEFAULT_ADMIN_ROLE();

        vm.startPrank(outsider);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, minterRole)
        );
        token.mint(alice, 1);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, agentRole)
        );
        token.setFrozen(alice, true);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, agentRole)
        );
        token.forcedTransfer(alice, bob, 1);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, agentRole)
        );
        token.pause();
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, distributorRole)
        );
        token.distribute(1e6);
        vm.expectRevert(
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, outsider, adminRole)
        );
        token.setLimits(1, 1, 0);
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // Holders
    // ------------------------------------------------------------------

    function test_CapTableTracksHolders() public {
        assertEq(token.holderCount(), 2);
        token.mint(carol, 10);
        assertEq(token.holderCount(), 3);

        (address[] memory accounts, uint256[] memory balances) = token.holders(0, 10);
        assertEq(accounts.length, 3);
        assertEq(accounts[0], alice);
        assertEq(balances[0], 500);
        assertEq(accounts[2], carol);

        (accounts,) = token.holders(1, 1);
        assertEq(accounts.length, 1);
        assertEq(accounts[0], bob);

        (accounts,) = token.holders(5, 10);
        assertEq(accounts.length, 0);

        vm.prank(carol);
        token.transfer(alice, 10); // carol exits
        assertEq(token.holderCount(), 2);
    }

    // ------------------------------------------------------------------
    // Rent distributions
    // ------------------------------------------------------------------

    function test_DistributionIsProRata() public {
        token.distribute(800e6); // 800 shares outstanding: 1 cUSD per share

        assertEq(token.claimableOf(alice), 500e6);
        assertEq(token.claimableOf(bob), 300e6);
        assertEq(token.totalDistributed(), 800e6);
        assertEq(token.distributionCount(), 1);
        assertEq(token.lastDistributionAt(), block.timestamp);
        assertEq(usd.balanceOf(address(token)), 800e6);
    }

    function test_TransfersDoNotMoveIncomeAlreadyEarned() public {
        token.distribute(800e6);
        vm.prank(alice);
        token.transfer(bob, 100); // now 400 / 400
        token.distribute(800e6);

        assertEq(token.claimableOf(alice), 500e6 + 400e6);
        assertEq(token.claimableOf(bob), 300e6 + 400e6);
    }

    function test_NewHoldersOnlyEarnFutureIncome() public {
        token.distribute(800e6);
        token.mint(carol, 200); // 1,000 shares now
        token.distribute(1_000e6);

        assertEq(token.claimableOf(carol), 200e6);
        assertEq(token.claimableOf(alice), 500e6 + 500e6);
    }

    function test_ClaimPaysOutAndResets() public {
        token.distribute(800e6);

        vm.expectEmit(true, false, false, true, address(token));
        emit PlinthToken.Claimed(alice, 500e6);
        vm.prank(alice);
        uint256 paid = token.claim();

        assertEq(paid, 500e6);
        assertEq(usd.balanceOf(alice), 500e6);
        assertEq(token.claimableOf(alice), 0);
        assertEq(token.claimedOf(alice), 500e6);
        assertEq(token.earnedOf(alice), 500e6);

        vm.prank(alice);
        vm.expectRevert(PlinthToken.ZeroAmount.selector);
        token.claim();
    }

    function test_FrozenOrPausedHoldersCanStillClaim() public {
        token.distribute(800e6);
        token.setFrozen(bob, true);
        token.pause();

        vm.prank(bob);
        token.claim();
        assertEq(usd.balanceOf(bob), 300e6);
    }

    function test_BurnedSharesStopEarning() public {
        token.distribute(800e6);
        token.burn(bob, 300);
        token.distribute(500e6);

        assertEq(token.claimableOf(bob), 300e6); // only the first round
        assertEq(token.claimableOf(alice), 500e6 + 500e6);
    }

    function test_RevertWhen_DistributingWithNoShares() public {
        PlinthToken empty = new PlinthToken("E", "E", registry, usd, 100, address(this));
        usd.approve(address(empty), 1e6);
        vm.expectRevert(PlinthToken.NoShares.selector);
        empty.distribute(1e6);
    }

    function testFuzz_IncomeIsNeverOverpaid(uint256 first, uint256 second, uint256 moved) public {
        first = bound(first, 1, 1_000_000e6);
        second = bound(second, 1, 1_000_000e6);
        moved = bound(moved, 0, 500);

        token.distribute(first);
        vm.prank(alice);
        token.transfer(bob, moved);
        token.distribute(second);

        uint256 owed = token.claimableOf(alice) + token.claimableOf(bob);
        assertLe(owed, first + second);
        // Rounding dust is at most one unit per holder per distribution.
        assertGe(owed + 4, first + second);
    }

    function testFuzz_EveryoneCanClaimTheirShare(uint256 amount) public {
        amount = bound(amount, 1, 1_000_000e6);
        token.distribute(amount);

        uint256 a = token.claimableOf(alice);
        uint256 b = token.claimableOf(bob);
        if (a > 0) {
            vm.prank(alice);
            token.claim();
        }
        if (b > 0) {
            vm.prank(bob);
            token.claim();
        }
        assertEq(usd.balanceOf(address(token)), amount - a - b);
    }
}
