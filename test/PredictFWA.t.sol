// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PredictFWA} from "../src/PredictFWA.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

interface Vm {
    function prank(address sender) external;
    function expectRevert(bytes calldata reason) external;
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data, uint64 count) external;
}

contract PredictFWATest {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 private constant SUPPLY = 1e27;
    address private constant HOLDER = address(0x1111);
    address private constant SPENDER = address(0x2222);
    address private constant RECIPIENT = address(0x3333);

    PredictFWA private token;

    function setUp() public {
        token = new PredictFWA();
    }

    function testMetadataAndInitialSupply() public view {
        assert(keccak256(bytes(token.name())) == keccak256("Predict FWA"));
        assert(keccak256(bytes(token.symbol())) == keccak256("PFWA"));
        assert(token.decimals() == 18);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
    }

    function testCreate2MintsOnceToDeployingContract() public {
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Transfer(address(0), address(this), SUPPLY);
        PredictFWA launched = new PredictFWA{salt: keccak256("PFWA deployment test")}();
        assert(launched.balanceOf(address(this)) == SUPPLY);
        assert(launched.totalSupply() == SUPPLY);
    }

    function testLaunchDistributionsClaimAndPoolTransfersAreExact() public {
        address distributor = address(0x4444);
        address poolManager = address(0x5555);
        assert(token.transfer(distributor, 100_000_000e18));
        assert(token.transfer(poolManager, 800_000_000e18));
        assert(token.transfer(RECIPIENT, 100_000_000e18));
        assert(token.balanceOf(address(this)) == 0);
        assert(token.balanceOf(RECIPIENT) == 100_000_000e18);

        vm.prank(distributor);
        assert(token.transfer(HOLDER, 100_000_000e18));
        assert(token.balanceOf(distributor) == 0);
        assert(token.balanceOf(HOLDER) == 100_000_000e18);

        uint256 trade = 7e18 + 1;
        vm.prank(poolManager);
        assert(token.transfer(HOLDER, trade));
        assert(token.balanceOf(HOLDER) == 100_000_000e18 + trade);
        vm.prank(HOLDER);
        assert(token.transfer(poolManager, trade));
        assert(token.balanceOf(poolManager) == 800_000_000e18);
        assert(token.balanceOf(HOLDER) == 100_000_000e18);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroTransferAndFullBalanceSelfTransfer() public {
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Transfer(HOLDER, RECIPIENT, 0);
        vm.prank(HOLDER);
        assert(token.transfer(RECIPIENT, 0));
        assert(token.transfer(address(this), SUPPLY));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }

    function testFuzzDelegatedTransferRespectsAllowance(uint256 rawLimit, uint256 rawAmount) public {
        uint256 limit = rawLimit % (SUPPLY + 1);
        uint256 amount = rawAmount % (SUPPLY + 1);
        vm.expectEmit(true, true, false, true, 1);
        emit IERC20.Approval(address(this), SPENDER, limit);
        assert(token.approve(SPENDER, limit));

        if (amount > limit) {
            vm.expectRevert(
                abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, limit, amount)
            );
            vm.prank(SPENDER);
            token.transferFrom(address(this), RECIPIENT, amount);
            assert(token.allowance(address(this), SPENDER) == limit);
            assert(token.balanceOf(address(this)) == SUPPLY);
            assert(token.balanceOf(RECIPIENT) == 0);
        } else {
            vm.prank(SPENDER);
            assert(token.transferFrom(address(this), RECIPIENT, amount));
            assert(token.allowance(address(this), SPENDER) == limit - amount);
            assert(token.balanceOf(address(this)) == SUPPLY - amount);
            assert(token.balanceOf(RECIPIENT) == amount);
        }
        assert(token.totalSupply() == SUPPLY);
    }

    function testUnlimitedAllowanceLastsUntilRevoked() public {
        assert(token.approve(SPENDER, type(uint256).max));
        vm.prank(SPENDER);
        assert(token.transferFrom(address(this), RECIPIENT, 1));
        assert(token.allowance(address(this), SPENDER) == type(uint256).max);

        assert(token.approve(SPENDER, 0));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, SPENDER, 0, 1));
        vm.prank(SPENDER);
        token.transferFrom(address(this), RECIPIENT, 1);
        assert(token.balanceOf(RECIPIENT) == 1);
        assert(token.balanceOf(address(this)) == SUPPLY - 1);
    }

    function testInsufficientBalancePreservesAllowanceAndBalances() public {
        assert(token.transfer(HOLDER, 9));
        vm.prank(HOLDER);
        assert(token.approve(SPENDER, 10));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, HOLDER, 9, 10));
        vm.prank(SPENDER);
        token.transferFrom(HOLDER, RECIPIENT, 10);
        assert(token.allowance(HOLDER, SPENDER) == 10);
        assert(token.balanceOf(HOLDER) == 9);
        assert(token.balanceOf(RECIPIENT) == 0);
    }

    function testDeployerCannotSpendHoldersBalanceOrMintMore() public {
        assert(token.transfer(HOLDER, 1));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(this), 0, 1));
        token.transferFrom(HOLDER, address(this), 1);
        (bool success,) = address(token).call(abi.encodeWithSignature("mint(address,uint256)", address(this), 1));
        assert(!success);
        assert(token.balanceOf(HOLDER) == 1);
        assert(token.balanceOf(address(this)) == SUPPLY - 1);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroRecipientAndSpenderRejected() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        token.transfer(address(0), 1);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        token.approve(address(0), 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }
}
