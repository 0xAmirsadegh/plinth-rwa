// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";

/// @notice Stand-in for a USDC-like stablecoin (6 decimals, EIP-2612) in tests and local deploys.
contract TestUSD is ERC20, ERC20Permit {
    constructor(address recipient, uint256 supply) ERC20("Test USD", "tUSD") ERC20Permit("Test USD") {
        _mint(recipient, supply);
    }

    function decimals() public pure override returns (uint8) {
        return 6;
    }
}
