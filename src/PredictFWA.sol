// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Fixed-supply PFWA. The deploying factory handles distribution after creation.
contract PredictFWA is ERC20 {
    constructor() ERC20("Predict FWA", "PFWA") {
        _mint(msg.sender, 1_000_000_000 * 10 ** decimals());
    }
}
