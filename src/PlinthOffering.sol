// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Permit.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {PlinthToken} from "./PlinthToken.sol";

/// @title PlinthOffering
/// @notice Primary sale of property shares at a fixed price in a stablecoin. Payment goes straight
///         to the issuer's treasury and new shares are minted to the buyer, so the offering never
///         holds funds. Only buyers who pass the token's compliance rules can buy.
/// @dev The offering needs MINTER_ROLE on the token. `buyWithPermit` lets a buyer pay with an
///      EIP-2612 permit in one transaction; a front-run permit can't block the purchase.
contract PlinthOffering is Ownable2Step, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    PlinthToken public immutable shares;
    IERC20 public immutable paymentToken;
    address public immutable treasury;
    uint256 public immutable pricePerShare; // in payment-token units
    uint256 public immutable sharesForSale;
    uint256 public immutable minPurchase;
    uint64 public immutable startsAt;
    uint64 public immutable endsAt;

    uint256 public sharesSold;
    uint256 public raised;
    uint256 public buyerCount;
    mapping(address buyer => uint256 shares) public purchasedBy;

    event Purchased(address indexed buyer, uint256 shares, uint256 cost);

    error ZeroAddress();
    error InvalidConfig();
    error NotOpen();
    error BelowMinimum(uint256 minPurchase);
    error SoldOut(uint256 available);
    error NotEligible(uint8 code);

    constructor(
        PlinthToken shares_,
        IERC20 paymentToken_,
        address treasury_,
        uint256 pricePerShare_,
        uint256 sharesForSale_,
        uint256 minPurchase_,
        uint64 startsAt_,
        uint64 endsAt_,
        address owner_
    ) Ownable(owner_) {
        if (address(shares_) == address(0) || address(paymentToken_) == address(0) || treasury_ == address(0)) {
            revert ZeroAddress();
        }
        if (pricePerShare_ == 0 || sharesForSale_ == 0 || minPurchase_ == 0 || endsAt_ <= startsAt_) {
            revert InvalidConfig();
        }
        shares = shares_;
        paymentToken = paymentToken_;
        treasury = treasury_;
        pricePerShare = pricePerShare_;
        sharesForSale = sharesForSale_;
        minPurchase = minPurchase_;
        startsAt = startsAt_;
        endsAt = endsAt_;
    }

    /// @notice Buy `amount` shares. The caller must have approved `cost(amount)` of the payment token.
    function buy(uint256 amount) external nonReentrant whenNotPaused {
        _buy(amount);
    }

    /// @notice Buy with an EIP-2612 permit for exactly `cost(amount)`: one transaction, no approval.
    function buyWithPermit(uint256 amount, uint256 deadline, uint8 v, bytes32 r, bytes32 s)
        external
        nonReentrant
        whenNotPaused
    {
        try IERC20Permit(address(paymentToken)).permit(msg.sender, address(this), cost(amount), deadline, v, r, s) {}
            catch {}
        _buy(amount);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    // ----------------------------------------------------------------------
    // Views
    // ----------------------------------------------------------------------

    function cost(uint256 amount) public view returns (uint256) {
        return amount * pricePerShare;
    }

    function available() public view returns (uint256) {
        return sharesForSale - sharesSold;
    }

    function isOpen() public view returns (bool) {
        return !paused() && block.timestamp >= startsAt && block.timestamp <= endsAt && available() > 0;
    }

    /// @notice Whether `buyer` could buy `amount` right now, as an ERC-1404 code from the token.
    function eligibility(address buyer, uint256 amount) external view returns (uint8) {
        return shares.detectTransferRestriction(address(0), buyer, amount);
    }

    // ----------------------------------------------------------------------
    // Internal
    // ----------------------------------------------------------------------

    function _buy(uint256 amount) internal {
        if (block.timestamp < startsAt || block.timestamp > endsAt) revert NotOpen();
        if (amount < minPurchase) revert BelowMinimum(minPurchase);
        uint256 left = available();
        if (amount > left) revert SoldOut(left);
        uint8 code = shares.detectTransferRestriction(address(0), msg.sender, amount);
        if (code != 0) revert NotEligible(code);

        uint256 price = cost(amount);
        sharesSold += amount;
        raised += price;
        if (purchasedBy[msg.sender] == 0) buyerCount += 1;
        purchasedBy[msg.sender] += amount;

        paymentToken.safeTransferFrom(msg.sender, treasury, price);
        shares.mint(msg.sender, amount);
        emit Purchased(msg.sender, amount, price);
    }
}
