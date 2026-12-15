// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

/// @title IdentityRegistry
/// @notice On-chain record of which wallets passed KYC, for which country, and until when.
///         Security tokens ask this registry before every transfer. One registry can serve
///         many tokens, so an investor verifies once and can hold any asset the issuer lists.
/// @dev Only a wallet's verification status, country code and expiry are stored on-chain. The
///      personal data behind them stays with the KYC provider, off-chain.
///      Roles: DEFAULT_ADMIN_ROLE manages agents and the country blocklist; AGENT_ROLE (a
///      compliance officer or the KYC provider's backend) registers and revokes investors.
contract IdentityRegistry is AccessControl {
    bytes32 public constant AGENT_ROLE = keccak256("AGENT_ROLE");

    struct Identity {
        uint16 country; // ISO 3166-1 numeric code
        uint64 expiresAt; // KYC must be renewed after this time
        uint64 verifiedAt;
    }

    mapping(address investor => Identity) private _identities;
    mapping(uint16 country => bool blocked) public isCountryBlocked;
    uint256 public investorCount;

    event IdentityRegistered(address indexed investor, uint16 country, uint64 expiresAt);
    event IdentityRevoked(address indexed investor);
    event CountryBlocked(uint16 indexed country, bool blocked);

    error ZeroAddress();
    error InvalidCountry();
    error ExpiryInPast(uint64 expiresAt);
    error NotRegistered(address investor);

    constructor(address admin) {
        if (admin == address(0)) revert ZeroAddress();
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(AGENT_ROLE, admin);
    }

    // ----------------------------------------------------------------------
    // Agents
    // ----------------------------------------------------------------------

    /// @notice Record (or renew) a wallet's KYC result.
    function registerIdentity(address investor, uint16 country, uint64 expiresAt) external onlyRole(AGENT_ROLE) {
        if (investor == address(0)) revert ZeroAddress();
        if (country == 0) revert InvalidCountry();
        if (expiresAt <= block.timestamp) revert ExpiryInPast(expiresAt);
        Identity storage id = _identities[investor];
        if (id.verifiedAt == 0) investorCount += 1;
        id.country = country;
        id.expiresAt = expiresAt;
        id.verifiedAt = uint64(block.timestamp);
        emit IdentityRegistered(investor, country, expiresAt);
    }

    /// @notice Remove a wallet's KYC, for example after a failed review. It can no longer receive
    ///         or send security tokens until it is registered again.
    function revokeIdentity(address investor) external onlyRole(AGENT_ROLE) {
        if (_identities[investor].verifiedAt == 0) revert NotRegistered(investor);
        delete _identities[investor];
        investorCount -= 1;
        emit IdentityRevoked(investor);
    }

    // ----------------------------------------------------------------------
    // Admin
    // ----------------------------------------------------------------------

    function setCountryBlocked(uint16 country, bool blocked) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (country == 0) revert InvalidCountry();
        isCountryBlocked[country] = blocked;
        emit CountryBlocked(country, blocked);
    }

    // ----------------------------------------------------------------------
    // Views
    // ----------------------------------------------------------------------

    /// @notice True when the wallet has KYC that hasn't expired. Country rules are checked
    ///         separately, so a token can explain exactly why a transfer is refused.
    function isVerified(address investor) public view returns (bool) {
        Identity storage id = _identities[investor];
        return id.verifiedAt != 0 && block.timestamp <= id.expiresAt;
    }

    function countryOf(address investor) external view returns (uint16) {
        return _identities[investor].country;
    }

    function identityOf(address investor) external view returns (Identity memory) {
        return _identities[investor];
    }
}
