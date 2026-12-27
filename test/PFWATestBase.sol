// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

interface PFWAVm {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data, address emitter) external;
    function expectRevert(bytes calldata reason) external;
    function prank(address sender) external;
}

abstract contract PFWATestBase {
    PFWAVm internal constant vm = PFWAVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant SUPPLY = 1_000_000_000e18;
    uint256 internal constant MAX = type(uint256).max;

    // All balance bounds are inclusive and at most SUPPLY.
    function bound(uint256 seed, uint256 upper) internal pure returns (uint256) {
        return seed <= upper ? seed : seed % (upper + 1);
    }

    function insufficientBalance(address owner, uint256 funds, uint256 amount) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, owner, funds, amount);
    }
}
