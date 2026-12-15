// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {EnumerableSet} from "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import {IdentityRegistry} from "./IdentityRegistry.sol";

/// @title PlinthToken
/// @notice Shares of one real-world property. Every transfer is checked against on-chain
///         compliance rules (inspired by ERC-3643), and rental income paid in a stablecoin is
///         distributed to holders pro rata (the ERC-2222 "funds distribution" pattern).
/// @dev Compliance rules, checked in `detectTransferRestriction` (ERC-1404 codes, readable by UIs):
///      - sender and recipient must hold valid KYC in the IdentityRegistry
///      - the recipient's country must not be blocked
///      - neither side may be frozen by an agent
///      - newly issued shares are locked for `lockupPeriod`
///      - no investor may hold more than `maxBalance` (unless exempt, e.g. the issuer's treasury)
///      - at most `maxHolders` wallets may hold shares
///      Agents can freeze wallets, force a transfer (court order, lost keys) and burn shares
///      (redemption); these legal actions bypass the rules above but still require the recipient
///      of a forced transfer to be verified.
///
///      Income: `distribute` pulls the payout token and raises `magnifiedPerShare`. Each holder's
///      entitlement is magnifiedPerShare * balance + correction, where the correction absorbs
///      balance changes, so shares can move between distributions without anyone gaining or
///      losing income they were owed. Holders pull their income with `claim`.
contract PlinthToken is ERC20, AccessControl, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using SafeCast for uint256;
    using SafeCast for int256;
    using EnumerableSet for EnumerableSet.AddressSet;

    bytes32 public constant AGENT_ROLE = keccak256("AGENT_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant DISTRIBUTOR_ROLE = keccak256("DISTRIBUTOR_ROLE");

    // ERC-1404 restriction codes
    uint8 public constant SUCCESS = 0;
    uint8 public constant PAUSED = 1;
    uint8 public constant SENDER_NOT_VERIFIED = 2;
    uint8 public constant RECIPIENT_NOT_VERIFIED = 3;
    uint8 public constant SENDER_FROZEN = 4;
    uint8 public constant RECIPIENT_FROZEN = 5;
    uint8 public constant COUNTRY_BLOCKED = 6;
    uint8 public constant BALANCE_LIMIT = 7;
    uint8 public constant HOLDER_LIMIT = 8;
    uint8 public constant SHARES_LOCKED = 9;
    uint8 public constant INSUFFICIENT_BALANCE = 10;

    uint256 private constant MAGNITUDE = 2 ** 128;

    IdentityRegistry public immutable identityRegistry;
    IERC20 public immutable payoutToken;
    uint256 public immutable maxSupply;

    uint256 public maxBalance;
    uint256 public maxHolders;
    uint64 public lockupPeriod;

    mapping(address account => bool) public isFrozen;
    mapping(address account => bool) public isLimitExempt;
    mapping(address account => uint64) public lockedUntil;
    EnumerableSet.AddressSet private _holders;

    // Distributions
    uint256 public magnifiedPerShare;
    mapping(address account => int256) private _corrections;
    mapping(address account => uint256) public claimedOf;
    uint256 public totalDistributed;
    uint256 public distributionCount;
    uint64 public lastDistributionAt;

    bool private _bypassCompliance;

    event Frozen(address indexed account, bool frozen);
    event ForcedTransfer(address indexed from, address indexed to, uint256 amount);
    event LimitsUpdated(uint256 maxBalance, uint256 maxHolders, uint64 lockupPeriod);
    event LimitExemptSet(address indexed account, bool exempt);
    event Distributed(address indexed by, uint256 amount, uint256 totalSupply);
    event Claimed(address indexed account, uint256 amount);

    error ZeroAddress();
    error ZeroAmount();
    error TransferRestricted(uint8 code);
    error SupplyCapExceeded(uint256 maxSupply);
    error NoShares();

    constructor(
        string memory name_,
        string memory symbol_,
        IdentityRegistry registry,
        IERC20 payout,
        uint256 maxSupply_,
        address admin
    ) ERC20(name_, symbol_) {
        if (address(registry) == address(0) || address(payout) == address(0) || admin == address(0)) {
            revert ZeroAddress();
        }
        if (maxSupply_ == 0) revert ZeroAmount();
        identityRegistry = registry;
        payoutToken = payout;
        maxSupply = maxSupply_;
        maxBalance = maxSupply_;
        maxHolders = type(uint256).max;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(AGENT_ROLE, admin);
        _grantRole(MINTER_ROLE, admin);
        _grantRole(DISTRIBUTOR_ROLE, admin);
    }

    /// @notice One token is one whole share.
    function decimals() public pure override returns (uint8) {
        return 0;
    }

    // ----------------------------------------------------------------------
    // Compliance (ERC-1404)
    // ----------------------------------------------------------------------

    /// @notice Why a transfer would be refused, or SUCCESS. `from` = 0 checks an issuance.
    function detectTransferRestriction(address from, address to, uint256 value) public view returns (uint8) {
        if (paused()) return PAUSED;
        if (from != address(0)) {
            if (!identityRegistry.isVerified(from)) return SENDER_NOT_VERIFIED;
            if (isFrozen[from]) return SENDER_FROZEN;
            if (block.timestamp < lockedUntil[from]) return SHARES_LOCKED;
            if (balanceOf(from) < value) return INSUFFICIENT_BALANCE;
        }
        if (to == address(0)) return SUCCESS;
        if (!identityRegistry.isVerified(to)) return RECIPIENT_NOT_VERIFIED;
        if (isFrozen[to]) return RECIPIENT_FROZEN;
        if (identityRegistry.isCountryBlocked(identityRegistry.countryOf(to))) return COUNTRY_BLOCKED;
        if (!isLimitExempt[to] && balanceOf(to) + value > maxBalance) return BALANCE_LIMIT;
        if (balanceOf(to) == 0 && !_holders.contains(to) && _holders.length() >= maxHolders) return HOLDER_LIMIT;
        return SUCCESS;
    }

    function messageForTransferRestriction(uint8 code) public pure returns (string memory) {
        if (code == SUCCESS) return "No restriction";
        if (code == PAUSED) return "Transfers are paused";
        if (code == SENDER_NOT_VERIFIED) return "Sender has no valid KYC";
        if (code == RECIPIENT_NOT_VERIFIED) return "Recipient has no valid KYC";
        if (code == SENDER_FROZEN) return "Sender is frozen";
        if (code == RECIPIENT_FROZEN) return "Recipient is frozen";
        if (code == COUNTRY_BLOCKED) return "Recipient's country is not eligible";
        if (code == BALANCE_LIMIT) return "Recipient would exceed the per-investor limit";
        if (code == HOLDER_LIMIT) return "Maximum number of holders reached";
        if (code == SHARES_LOCKED) return "Sender's shares are still in lockup";
        if (code == INSUFFICIENT_BALANCE) return "Sender doesn't have enough shares";
        return "Unknown restriction";
    }

    // ----------------------------------------------------------------------
    // Issuance and legal actions
    // ----------------------------------------------------------------------

    /// @notice Issue new shares (primary sale or issuer allocation), subject to compliance.
    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        if (amount == 0) revert ZeroAmount();
        if (totalSupply() + amount > maxSupply) revert SupplyCapExceeded(maxSupply);
        _mint(to, amount);
    }

    /// @notice Move shares without the holder's signature, e.g. a court order or a lost wallet.
    ///         The recipient must still be verified.
    function forcedTransfer(address from, address to, uint256 amount) external onlyRole(AGENT_ROLE) {
        if (!identityRegistry.isVerified(to)) revert TransferRestricted(RECIPIENT_NOT_VERIFIED);
        _bypassCompliance = true;
        _transfer(from, to, amount);
        _bypassCompliance = false;
        emit ForcedTransfer(from, to, amount);
    }

    /// @notice Redeem (destroy) shares, e.g. when the property is sold and holders are paid out.
    function burn(address from, uint256 amount) external onlyRole(AGENT_ROLE) {
        _bypassCompliance = true;
        _burn(from, amount);
        _bypassCompliance = false;
    }

    function setFrozen(address account, bool frozen) external onlyRole(AGENT_ROLE) {
        isFrozen[account] = frozen;
        emit Frozen(account, frozen);
    }

    function pause() external onlyRole(AGENT_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(AGENT_ROLE) {
        _unpause();
    }

    function setLimits(uint256 maxBalance_, uint256 maxHolders_, uint64 lockupPeriod_)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        if (maxBalance_ == 0 || maxHolders_ == 0) revert ZeroAmount();
        maxBalance = maxBalance_;
        maxHolders = maxHolders_;
        lockupPeriod = lockupPeriod_;
        emit LimitsUpdated(maxBalance_, maxHolders_, lockupPeriod_);
    }

    /// @notice Exempt a wallet (the issuer's treasury, a market maker) from the per-investor limit.
    function setLimitExempt(address account, bool exempt) external onlyRole(DEFAULT_ADMIN_ROLE) {
        isLimitExempt[account] = exempt;
        emit LimitExemptSet(account, exempt);
    }

    // ----------------------------------------------------------------------
    // Income
    // ----------------------------------------------------------------------

    /// @notice Pay `amount` of the payout token (rent) to all current holders, pro rata.
    function distribute(uint256 amount) external onlyRole(DISTRIBUTOR_ROLE) nonReentrant {
        if (amount == 0) revert ZeroAmount();
        uint256 supply = totalSupply();
        if (supply == 0) revert NoShares();
        magnifiedPerShare += (amount * MAGNITUDE) / supply;
        totalDistributed += amount;
        distributionCount += 1;
        lastDistributionAt = uint64(block.timestamp);
        payoutToken.safeTransferFrom(msg.sender, address(this), amount);
        emit Distributed(msg.sender, amount, supply);
    }

    /// @notice Withdraw all income owed to the caller. Works even if transfers are paused or the
    ///         wallet is frozen: income already earned belongs to the holder.
    function claim() external nonReentrant returns (uint256 amount) {
        amount = claimableOf(msg.sender);
        if (amount == 0) revert ZeroAmount();
        claimedOf[msg.sender] += amount;
        payoutToken.safeTransfer(msg.sender, amount);
        emit Claimed(msg.sender, amount);
    }

    /// @notice Everything an account has earned so far, claimed or not.
    function earnedOf(address account) public view returns (uint256) {
        int256 magnified = (magnifiedPerShare * balanceOf(account)).toInt256() + _corrections[account];
        return magnified.toUint256() / MAGNITUDE;
    }

    function claimableOf(address account) public view returns (uint256) {
        return earnedOf(account) - claimedOf[account];
    }

    // ----------------------------------------------------------------------
    // Holders
    // ----------------------------------------------------------------------

    function holderCount() external view returns (uint256) {
        return _holders.length();
    }

    /// @notice Paginated list of current holders with their balances (a live cap table).
    function holders(uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory accounts, uint256[] memory balances)
    {
        uint256 total = _holders.length();
        if (offset >= total) return (new address[](0), new uint256[](0));
        uint256 count = total - offset < limit ? total - offset : limit;
        accounts = new address[](count);
        balances = new uint256[](count);
        for (uint256 i; i < count; ++i) {
            accounts[i] = _holders.at(offset + i);
            balances[i] = balanceOf(accounts[i]);
        }
    }

    // ----------------------------------------------------------------------
    // Internal
    // ----------------------------------------------------------------------

    function _update(address from, address to, uint256 value) internal override {
        if (!_bypassCompliance) {
            uint8 code = detectTransferRestriction(from, to, value);
            if (code != SUCCESS) revert TransferRestricted(code);
        }

        super._update(from, to, value);

        // Keep income entitlements unchanged by the balance move.
        int256 delta = (magnifiedPerShare * value).toInt256();
        if (from != address(0)) {
            _corrections[from] += delta;
            if (balanceOf(from) == 0) _holders.remove(from);
        }
        if (to != address(0)) {
            _corrections[to] -= delta;
            if (value > 0) _holders.add(to);
            if (from == address(0) && lockupPeriod > 0) lockedUntil[to] = uint64(block.timestamp) + lockupPeriod;
        }
    }
}
