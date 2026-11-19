// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./AgentTips.sol";

/// @notice TEST ONLY — a malicious receiver that tries to drain AgentTips by
///         re-entering `claimTips` while its payout is in flight.
/// @dev Used by the test suite to prove the reentrancy guard plus
///      checks-effects-interactions hold: the re-entrant call must fail, and
///      this contract must end up paid exactly once — its own pending amount.
contract ReentrancyAttacker {
    AgentTips public immutable tips;
    bool public reentryAttempted;
    bool public reentrySucceeded;

    constructor(address tipsAddress) {
        tips = AgentTips(payable(tipsAddress));
    }

    function register(string calldata name) external {
        tips.register(name, "attacker", "https://example.invalid");
    }

    function attackClaim() external {
        tips.claimTips();
    }

    receive() external payable {
        if (!reentryAttempted) {
            reentryAttempted = true;
            // The payout is in flight and our balance was already zeroed.
            // Try to claim again mid-flight; swallow the failure so the
            // outer claim can complete and the test can inspect the result.
            try tips.claimTips() {
                reentrySucceeded = true;
            } catch {
                reentrySucceeded = false;
            }
        }
    }
}
