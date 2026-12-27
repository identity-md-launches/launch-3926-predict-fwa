// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PredictFWA} from "../src/PredictFWA.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {PFWATestBase, PFWAVm} from "./PFWATestBase.sol";

contract PFWAFactory {
    function deploy() external returns (PredictFWA) {
        return new PredictFWA{salt: keccak256("PFWA")}();
    }
}

/// forge-config: default.fuzz.runs = 1000
contract PredictFWABoundariesTest is PFWATestBase {
    address private constant ALICE = address(0xA11CE);
    address private constant BOB = address(0xB0B);
    address private constant SPENDER = address(0x5EED);
    PredictFWA private token;

    function setUp() public {
        token = new PredictFWA();
    }

    function testFactoryDeploymentEmitsExactlyOneMintToImmediateCreator() public {
        PFWAFactory factory = new PFWAFactory();
        vm.recordLogs();
        vm.prank(ALICE);
        PredictFWA launched = factory.deploy();
        PFWAVm.Log[] memory logs = vm.getRecordedLogs();

        assert(logs.length == 1);
        assert(logs[0].emitter == address(launched));
        assert(logs[0].topics.length == 3);
        assert(logs[0].topics[0] == IERC20.Transfer.selector);
        assert(logs[0].topics[1] == bytes32(0));
        assert(logs[0].topics[2] == bytes32(uint256(uint160(address(factory)))));
        assert(keccak256(logs[0].data) == keccak256(abi.encode(SUPPLY)));
        assert(launched.balanceOf(address(factory)) == SUPPLY);
        assert(launched.balanceOf(ALICE) == 0);
        assert(launched.balanceOf(address(launched)) == 0);
        assert(launched.totalSupply() == SUPPLY);
    }

    function testFullSupplyCanMoveButEvenSelfTransfersNeedFunds() public {
        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Transfer(address(this), ALICE, SUPPLY);
        assert(token.transfer(ALICE, SUPPLY));

        vm.expectRevert(insufficientBalance(address(this), 0, 1));
        token.transfer(ALICE, 1);
        vm.expectRevert(insufficientBalance(ALICE, SUPPLY, SUPPLY + 1));
        vm.prank(ALICE);
        token.transfer(ALICE, SUPPLY + 1);
        vm.expectRevert(insufficientBalance(ALICE, SUPPLY, MAX));
        vm.prank(ALICE);
        token.transfer(BOB, MAX);

        assert(token.balanceOf(address(this)) == 0);
        assert(token.balanceOf(ALICE) == SUPPLY);
        assert(token.balanceOf(BOB) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroSenderCannotTransferOrApprove() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSender.selector, address(0)));
        vm.prank(address(0));
        token.transfer(ALICE, 0);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        vm.prank(address(0));
        token.approve(SPENDER, MAX);
        assert(token.allowance(address(0), SPENDER) == 0);
        assert(token.balanceOf(address(0)) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroTransferFromEmitsEvenWithoutBalanceOrAllowance() public {
        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Transfer(ALICE, BOB, 0);
        vm.prank(SPENDER);
        assert(token.transferFrom(ALICE, BOB, 0));
        assert(token.allowance(ALICE, SPENDER) == 0);
        assert(token.balanceOf(ALICE) == 0);
        assert(token.balanceOf(BOB) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroReceiverRollsBackAllowanceAndAllowsRetry() public {
        assert(token.approve(SPENDER, SUPPLY));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(SPENDER);
        token.transferFrom(address(this), address(0), SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
        assert(token.allowance(address(this), SPENDER) == SUPPLY);

        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Transfer(address(this), BOB, SUPPLY);
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), BOB, SUPPLY));
        assert(token.allowance(address(this), SPENDER) == 0);
        assert(token.balanceOf(address(this)) == 0);
        assert(token.balanceOf(BOB) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }

    function testDelegatedSelfTransferConsumesOnlyTheCallersAllowance() public {
        assert(token.transfer(ALICE, 1));
        assert(token.approve(SPENDER, MAX));
        vm.prank(ALICE);
        assert(token.approve(BOB, MAX));
        vm.prank(ALICE);
        assert(token.approve(SPENDER, 1));

        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Transfer(ALICE, ALICE, 1);
        vm.prank(SPENDER);
        assert(token.transferFrom(ALICE, ALICE, 1));
        assert(token.allowance(ALICE, SPENDER) == 0);
        assert(token.allowance(ALICE, BOB) == MAX);
        assert(token.allowance(address(this), SPENDER) == MAX);

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(ALICE, BOB, 1);
        assert(token.balanceOf(ALICE) == 1);
        assert(token.balanceOf(BOB) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testOneBelowMaxIsFiniteEvenWhenApprovedBeforeFunding() public {
        vm.prank(ALICE);
        assert(token.approve(SPENDER, MAX - 1));
        assert(token.transfer(ALICE, SUPPLY));
        vm.prank(SPENDER);
        assert(token.transferFrom(ALICE, BOB, SUPPLY));
        assert(token.allowance(ALICE, SPENDER) == MAX - 1 - SUPPLY);
        assert(token.balanceOf(BOB) == SUPPLY);
        assert(token.balanceOf(ALICE) == 0);
    }

    function testNoFurtherMintOrBurnEvenWithApproval() public {
        assert(token.transfer(ALICE, 1));
        vm.prank(ALICE);
        assert(token.approve(address(this), 1));
        _expectUnavailable(ALICE, abi.encodeWithSignature("mint(address,uint256)", ALICE, 1));
        _expectUnavailable(address(this), abi.encodeWithSignature("mint(uint256)", 1));
        _expectUnavailable(ALICE, abi.encodeWithSignature("burn(uint256)", 1));
        _expectUnavailable(address(this), abi.encodeWithSignature("burnFrom(address,uint256)", ALICE, 1));
        assert(token.allowance(ALICE, address(this)) == 1);
        assert(token.balanceOf(ALICE) == 1);
        assert(token.balanceOf(address(this)) == SUPPLY - 1);
        assert(token.totalSupply() == SUPPLY);
    }

    function testFuzz_ReplaceUnlimitedApprovalAndReturnInTwoParts(uint256 amountSeed, uint256 splitSeed) public {
        uint256 amount = 1 + bound(amountSeed, SUPPLY - 1);
        uint256 first = bound(splitSeed, amount);
        assert(token.transfer(ALICE, amount));
        vm.prank(ALICE);
        assert(token.approve(SPENDER, MAX));

        vm.expectEmit(true, true, false, true, address(token));
        emit IERC20.Approval(ALICE, SPENDER, amount);
        vm.prank(ALICE);
        assert(token.approve(SPENDER, amount));
        assert(token.allowance(ALICE, SPENDER) == amount);
        vm.prank(SPENDER);
        assert(token.transferFrom(ALICE, address(this), first));
        uint256 rest = amount - first;
        assert(token.balanceOf(ALICE) == rest);
        assert(token.balanceOf(address(this)) == SUPPLY - rest);
        assert(token.allowance(ALICE, SPENDER) == rest);

        vm.prank(SPENDER);
        assert(token.transferFrom(ALICE, address(this), rest));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(ALICE) == 0);
        assert(token.balanceOf(SPENDER) == 0);
        assert(token.allowance(ALICE, SPENDER) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testFuzz_UnlimitedApprovalCannotOverdrawByOne(uint256 seed) public {
        uint256 funds = bound(seed, SUPPLY - 1);
        assert(token.transfer(ALICE, funds));
        vm.prank(ALICE);
        assert(token.approve(SPENDER, MAX));

        vm.expectRevert(insufficientBalance(ALICE, funds, funds + 1));
        vm.prank(SPENDER);
        token.transferFrom(ALICE, BOB, funds + 1);
        assert(token.balanceOf(ALICE) == funds);
        assert(token.balanceOf(BOB) == 0);
        assert(token.allowance(ALICE, SPENDER) == MAX);

        assert(token.transfer(ALICE, 1));
        vm.prank(SPENDER);
        assert(token.transferFrom(ALICE, BOB, funds + 1));
        assert(token.balanceOf(ALICE) == 0);
        assert(token.balanceOf(BOB) == funds + 1);
        assert(token.allowance(ALICE, SPENDER) == MAX);
        assert(token.totalSupply() == SUPPLY);
    }

    function _expectUnavailable(address caller, bytes memory data) private {
        vm.prank(caller);
        (bool success,) = address(token).call(data);
        assert(!success);
    }
}
