// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PredictFWA} from "../src/PredictFWA.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {PFWATestBase} from "./PFWATestBase.sol";

uint256 constant ACTOR_COUNT = 4;

contract PFWAHandler is PFWATestBase {
    PredictFWA public immutable token;
    address[ACTOR_COUNT] public actors;
    mapping(address => uint256) public expectedBalance;
    mapping(address => mapping(address => uint256)) public expectedAllowance;
    bool public unexpectedResult;

    constructor() {
        token = new PredictFWA();
        actors = [address(this), address(0xA11CE), address(0xB0B), address(0xCA11)];

        // Every actor starts funded and can spend for a neighbour from the first call.
        uint256 share = SUPPLY / ACTOR_COUNT;
        for (uint256 i; i < ACTOR_COUNT; ++i) {
            address owner = actors[i];
            if (i != 0) require(token.transfer(owner, share));
            expectedBalance[owner] = share;
            _approve(owner, actors[(i + 1) % ACTOR_COUNT], share / 2);
        }
    }

    function transfer(uint8 fromSeed, uint8 toSeed, uint256 seed) external {
        address from = actors[fromSeed % ACTOR_COUNT];
        address to = actors[toSeed % ACTOR_COUNT];
        uint256 funds = expectedBalance[from];
        uint256 amount = _amount(seed, funds);
        bytes memory expectedError;
        if (amount > funds) expectedError = insufficientBalance(from, funds, amount);
        if (_call(from, abi.encodeCall(token.transfer, (to, amount)), expectedError)) {
            _move(from, to, amount);
        }
    }

    function approve(uint8 ownerSeed, uint8 spenderSeed, uint8 mode, uint256 amount) external {
        address owner = actors[ownerSeed % ACTOR_COUNT];
        address spender = actors[spenderSeed % ACTOR_COUNT];
        mode %= 6;
        if (mode == 0) amount = 0;
        else if (mode == 1) amount = MAX;
        else if (mode == 2) amount = MAX - 1;
        else if (mode == 3) amount = expectedBalance[owner];
        else if (mode == 4) amount = bound(amount, SUPPLY);
        _approve(owner, spender, amount);
    }

    function transferFrom(uint8 ownerSeed, uint8 spenderSeed, uint8 toSeed, uint256 seed) external {
        address owner = actors[ownerSeed % ACTOR_COUNT];
        address spender = actors[spenderSeed % ACTOR_COUNT];
        address to = actors[toSeed % ACTOR_COUNT];
        uint256 allowance = expectedAllowance[owner][spender];
        uint256 funds = expectedBalance[owner];
        uint256 limit = allowance < funds ? allowance : funds;
        uint256 amount = _amount(seed, limit);
        bytes memory expectedError;
        if (amount > allowance) {
            expectedError =
                abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, spender, allowance, amount);
        } else if (amount > funds) {
            expectedError = insufficientBalance(owner, funds, amount);
        }
        if (_call(spender, abi.encodeCall(token.transferFrom, (owner, to, amount)), expectedError)) {
            if (allowance != MAX) expectedAllowance[owner][spender] -= amount;
            _move(owner, to, amount);
        }
    }

    function _approve(address owner, address spender, uint256 amount) private {
        if (_call(owner, abi.encodeCall(token.approve, (spender, amount)), "")) {
            expectedAllowance[owner][spender] = amount;
        }
    }

    function _move(address from, address to, uint256 amount) private {
        if (from == to) return;
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    function _amount(uint256 seed, uint256 limit) private pure returns (uint256) {
        uint256 mode = seed % 8;
        if (mode == 0) return 0;
        if (mode == 1) return 1;
        if (mode == 2) return limit;
        if (mode == 3) return limit + 1;
        if (mode == 4) return MAX;
        return bound(seed / 8, limit);
    }

    // Foundry may discard handler reverts. Persist any mismatch for the invariant to report.
    function _call(address caller, bytes memory data, bytes memory expectedError) private returns (bool) {
        vm.prank(caller);
        (bool success, bytes memory result) = address(token).call(data);
        bool shouldSucceed = expectedError.length == 0;
        bytes memory expected = shouldSucceed ? abi.encode(true) : expectedError;
        if (success != shouldSucceed || keccak256(result) != keccak256(expected)) {
            unexpectedResult = true;
            return false;
        }
        return success;
    }
}

/// forge-config: default.invariant.runs = 256
/// forge-config: default.invariant.depth = 64
contract PredictFWAInvariantTest is PFWATestBase {
    error BalanceMismatch(address holder, uint256 expected, uint256 actual);
    error AllowanceMismatch(address owner, address spender, uint256 expected, uint256 actual);

    PFWAHandler private handler;
    PredictFWA private token;
    address[ACTOR_COUNT] private actors;

    function setUp() public {
        handler = new PFWAHandler();
        token = handler.token();
        for (uint256 i; i < ACTOR_COUNT; ++i) {
            actors[i] = handler.actors(i);
        }
    }

    // Limit random calls to the handler so every possible holder is accounted for.
    function targetContracts() external view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariant_fixedSupplyAndExactHolderBalances() public view {
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
        uint256 held;
        for (uint256 i; i < ACTOR_COUNT; ++i) {
            address actor = actors[i];
            uint256 balance = token.balanceOf(actor);
            uint256 expected = handler.expectedBalance(actor);
            if (balance != expected) revert BalanceMismatch(actor, expected, balance);
            held += balance;
        }
        assert(held == SUPPLY);
    }

    function invariant_eachAllowanceMatchesApprovalsAndSpending() public view {
        for (uint256 i; i < ACTOR_COUNT; ++i) {
            address owner = actors[i];
            for (uint256 j; j < ACTOR_COUNT; ++j) {
                address spender = actors[j];
                uint256 expected = handler.expectedAllowance(owner, spender);
                uint256 actual = token.allowance(owner, spender);
                if (actual != expected) revert AllowanceMismatch(owner, spender, expected, actual);
            }
        }
    }

    function invariant_onlyAffordableAndAuthorizedCallsSucceed() public view {
        assert(!handler.unexpectedResult());
    }

    function invariant_metadataIsStable() public view {
        assert(keccak256(bytes(token.name())) == keccak256("Predict FWA"));
        assert(keccak256(bytes(token.symbol())) == keccak256("PFWA"));
        assert(token.decimals() == 18);
    }

    // At the end of each sequence every holder can still return their entire balance.
    function afterInvariant() public {
        address deployer = actors[0];
        for (uint256 i = 1; i < ACTOR_COUNT; ++i) {
            uint256 amount = token.balanceOf(actors[i]);
            vm.prank(actors[i]);
            assert(token.transfer(deployer, amount));
            assert(token.balanceOf(actors[i]) == 0);
        }
        assert(token.balanceOf(deployer) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }
}
