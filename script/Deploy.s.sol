// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IdentityRegistry} from "../src/IdentityRegistry.sol";
import {PlinthToken} from "../src/PlinthToken.sol";
import {PlinthOffering} from "../src/PlinthOffering.sol";
import {TestUSD} from "../test/mocks/TestUSD.sol";

/// @notice Deploys Plinth for the live demo: Elm Court Residences, a fictional 24-unit building
///         split into 10,000 shares at 5 cUSD each.
/// @dev Required env: RELAYER_ADDRESS (the dApp backend: registers demo KYC and pays the hourly rent).
///
///      On Base Sepolia, rent and sale proceeds use cUSD from the Canal project; elsewhere a local
///      test stablecoin is deployed. The issuer (deployer) keeps 2,000 shares in its treasury and
///      offers 8,000. Demo limits: 1,000 shares per investor, 2,000 holders, 5-minute lockup.
///      Country code 999 is blocked to demonstrate the jurisdiction rule without naming a real
///      country.
contract Deploy is Script {
    uint256 internal constant BASE_SEPOLIA = 84532;
    address internal constant CANAL_USD = 0x190F1B0200b7aC3a288E5bA24F021F7F71640e5D;

    uint256 internal constant TOTAL_SHARES = 10_000;
    uint256 internal constant ISSUER_SHARES = 2_000;
    uint256 internal constant SHARES_FOR_SALE = 8_000;
    uint256 internal constant PRICE = 5e6; // 5 cUSD
    uint256 internal constant MONTHLY_RENT = 300e6; // 7.2% a year on a 50,000 cUSD valuation
    uint256 internal constant RELAYER_RENT_BUDGET = 2_000_000e6;
    uint16 internal constant ISSUER_COUNTRY = 124; // Canada
    uint16 internal constant DEMO_BLOCKED_COUNTRY = 999;

    IdentityRegistry public registry;
    PlinthToken public token;
    PlinthOffering public offering;

    function run() external {
        address deployer = msg.sender;
        address relayer = vm.envAddress("RELAYER_ADDRESS");

        vm.startBroadcast();

        IERC20 usd =
            block.chainid == BASE_SEPOLIA ? IERC20(CANAL_USD) : IERC20(address(new TestUSD(deployer, 1_000_000_000e6)));

        registry = new IdentityRegistry(deployer);
        registry.grantRole(registry.AGENT_ROLE(), relayer);
        registry.registerIdentity(deployer, ISSUER_COUNTRY, uint64(block.timestamp + 3650 days));
        registry.setCountryBlocked(DEMO_BLOCKED_COUNTRY, true);

        token = new PlinthToken("Elm Court Residences", "ELMC", registry, usd, TOTAL_SHARES, deployer);
        token.setLimits(1_000, 2_000, 5 minutes);
        token.setLimitExempt(deployer, true);
        token.mint(deployer, ISSUER_SHARES);

        offering = new PlinthOffering(
            token,
            usd,
            deployer,
            PRICE,
            SHARES_FOR_SALE,
            1,
            uint64(block.timestamp),
            uint64(block.timestamp + 365 days),
            deployer
        );
        token.grantRole(token.MINTER_ROLE(), address(offering));
        token.grantRole(token.DISTRIBUTOR_ROLE(), relayer);

        // The relayer pays one month of rent every hour (see app/netlify/functions/rent.ts).
        usd.transfer(relayer, RELAYER_RENT_BUDGET);
        // First month's rent right away, so the income numbers are live from the start.
        usd.approve(address(token), MONTHLY_RENT);
        token.distribute(MONTHLY_RENT);

        vm.stopBroadcast();

        console2.log("IdentityRegistry :", address(registry));
        console2.log("PlinthToken      :", address(token));
        console2.log("PlinthOffering   :", address(offering));
        console2.log("Payout token     :", address(usd));
    }
}
