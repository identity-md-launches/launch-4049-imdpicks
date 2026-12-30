// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPicks} from "../src/IMDPicks.sol";
import {IMDPicksTestBase, Vm} from "./IMDPicksTestBase.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

/// forge-config: default.fuzz.runs = 1000
contract IMDPicksTest is IMDPicksTestBase {
    IMDPicks private token;

    function setUp() public {
        // This contract is the immediate deployer, just as the factory is at launch.
        VM.expectEmit(true, true, false, true);
        emit IERC20.Transfer(address(0), address(this), SUPPLY);
        token = new IMDPicks{salt: keccak256("IMDPicks test")}();
    }

    function testMetadataAndInitialAllocation() public view {
        assert(keccak256(bytes(token.name())) == keccak256("IMDPicks"));
        assert(keccak256(bytes(token.symbol())) == keccak256("IMDPICKS"));
        assert(token.decimals() == 18);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(token)) == 0);
    }

    function testFreshDeploymentMintsOnceToItsOwnDeployer() public {
        VM.recordLogs();
        VM.prank(ALICE);
        IMDPicks other = new IMDPicks();
        Vm.Log[] memory logs = VM.getRecordedLogs();

        uint256 transfers;
        for (uint256 i; i < logs.length; ++i) {
            Vm.Log memory entry = logs[i];
            if (entry.emitter != address(other) || entry.topics.length == 0) continue;
            if (entry.topics[0] != IERC20.Transfer.selector) continue;
            ++transfers;
            assert(entry.topics.length == 3);
            assert(entry.topics[1] == bytes32(0));
            assert(entry.topics[2] == bytes32(uint256(uint160(ALICE))));
            assert(abi.decode(entry.data, (uint256)) == SUPPLY);
        }
        assert(transfers == 1);
        assert(other.totalSupply() == SUPPLY);
        assert(other.balanceOf(ALICE) == SUPPLY);
        assert(other.balanceOf(address(this)) == 0);
        assert(token.balanceOf(ALICE) == 0);
    }

    function testLaunchTransfersClaimAndTradingRoundTrip() public {
        address distributor = address(0xD157);
        address manager = address(0xB001);
        address remainder = address(0xCAFE);
        uint256 share = SUPPLY / 10;
        uint256 pool = 8 * share;

        assert(token.transfer(distributor, share));
        assert(token.transfer(manager, pool));
        assert(token.transfer(remainder, share));
        assert(token.balanceOf(address(this)) == 0);
        assert(token.balanceOf(distributor) == share);
        assert(token.balanceOf(manager) == pool);
        assert(token.balanceOf(remainder) == share);

        VM.prank(distributor);
        assert(token.transfer(ALICE, share));
        assert(token.balanceOf(distributor) == 0);
        assert(token.balanceOf(ALICE) == share);

        uint256 bought = 42e18 + 1;
        VM.prank(manager);
        assert(token.transfer(BOB, bought));
        assert(token.balanceOf(BOB) == bought);
        assert(token.balanceOf(manager) == pool - bought);
        VM.prank(BOB);
        assert(token.transfer(manager, bought));
        assert(token.balanceOf(BOB) == 0);
        assert(token.balanceOf(manager) == pool);
        assert(token.totalSupply() == SUPPLY);
    }

    function testDeployerCannotMintAgain() public {
        (bool success,) = address(token).call(abi.encodeWithSignature("mint(address,uint256)", ALICE, 1));
        assert(!success);
        assert(token.balanceOf(ALICE) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testNeitherHolderNorApprovedSpenderCanChangeSupply() public {
        assert(token.transfer(ALICE, SUPPLY));
        VM.prank(ALICE);
        assert(token.approve(BOB, SUPPLY));

        VM.prank(BOB);
        (bool minted,) = address(token).call(abi.encodeWithSignature("mint(address,uint256)", BOB, 1));
        VM.prank(ALICE);
        (bool burned,) = address(token).call(abi.encodeWithSignature("burn(uint256)", 1));
        VM.prank(BOB);
        (bool burnedFrom,) = address(token).call(abi.encodeWithSignature("burnFrom(address,uint256)", ALICE, 1));
        assert(!minted && !burned && !burnedFrom);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(ALICE) == SUPPLY);
        assert(token.balanceOf(BOB) == 0);
        assert(token.allowance(ALICE, BOB) == SUPPLY);
    }

    function testDeployerCannotSpendHolderBalanceWithoutApproval() public {
        assert(token.transfer(ALICE, SUPPLY));
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(this), 0, 1));
        token.transferFrom(ALICE, address(this), 1);
        assert(token.balanceOf(ALICE) == SUPPLY);
        assert(token.balanceOf(address(this)) == 0);
    }

    function testZeroAndSelfTransfersPreserveBalance() public {
        VM.expectEmit(true, true, false, true);
        emit IERC20.Transfer(ALICE, BOB, 0);
        VM.prank(ALICE);
        assert(token.transfer(BOB, 0));
        assert(token.transfer(address(this), SUPPLY));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(BOB) == 0);
    }

    function testZeroRecipientAndSpenderRevert() public {
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        token.transfer(address(0), 1);
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        token.approve(address(0), 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroSenderCannotTransferOrApprove() public {
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSender.selector, address(0)));
        VM.prank(address(0));
        token.transfer(ALICE, 1);
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        VM.prank(address(0));
        token.approve(ALICE, 1);
        assert(token.allowance(address(0), ALICE) == 0);
        assert(token.balanceOf(ALICE) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testInvalidDelegatedRecipientRollsBackAllowance() public {
        assert(token.approve(BOB, 1));
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        VM.prank(BOB);
        token.transferFrom(address(this), address(0), 1);
        assert(token.allowance(address(this), BOB) == 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
        assert(token.totalSupply() == SUPPLY);
    }

    function testMaxTransferCannotOverdrawEvenToSelf() public {
        uint256 amount = type(uint256).max;
        VM.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, amount)
        );
        token.transfer(address(this), amount);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }

    function testZeroDelegatedTransferNeedsNoBalanceOrApproval() public {
        VM.expectEmit(true, true, false, true);
        emit IERC20.Transfer(ALICE, BOB, 0);
        assert(token.transferFrom(ALICE, BOB, 0));
        assert(token.allowance(ALICE, address(this)) == 0);
        assert(token.balanceOf(ALICE) == 0);
        assert(token.balanceOf(BOB) == 0);
    }

    function testDelegatedSelfTransferUsesUpApprovalWithoutMovingTokens() public {
        assert(token.approve(BOB, SUPPLY));
        VM.expectEmit(true, true, false, true);
        emit IERC20.Transfer(address(this), address(this), SUPPLY);
        VM.prank(BOB);
        assert(token.transferFrom(address(this), address(this), SUPPLY));
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.allowance(address(this), BOB) == 0);
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 0, 1));
        VM.prank(BOB);
        token.transferFrom(address(this), BOB, 1);
        assert(token.balanceOf(BOB) == 0);
    }

    function testOnlyMaxAllowanceStaysUnchangedWhenSpent() public {
        uint256 unlimited = type(uint256).max;
        assert(token.approve(BOB, unlimited - 1));
        VM.prank(BOB);
        assert(token.transferFrom(address(this), ALICE, 1));
        assert(token.allowance(address(this), BOB) == unlimited - 2);

        assert(token.approve(BOB, unlimited));
        VM.prank(BOB);
        assert(token.transferFrom(address(this), ALICE, 1));
        assert(token.allowance(address(this), BOB) == unlimited);
        VM.prank(BOB);
        assert(token.transferFrom(address(this), ALICE, SUPPLY - 2));
        assert(token.allowance(address(this), BOB) == unlimited);
        assert(token.balanceOf(ALICE) == SUPPLY);
        assert(token.balanceOf(address(this)) == 0);

        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), 0, 1));
        VM.prank(BOB);
        token.transferFrom(address(this), ALICE, 1);
        assert(token.allowance(address(this), BOB) == unlimited);
    }

    function testReplacingAndRevokingApprovalAffectsOnlyThatSpender() public {
        assert(token.approve(ALICE, 1));
        assert(token.approve(BOB, type(uint256).max));
        VM.expectEmit(true, true, false, true);
        emit IERC20.Approval(address(this), BOB, 2);
        assert(token.approve(BOB, 2));
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 2, 3));
        VM.prank(BOB);
        token.transferFrom(address(this), BOB, 3);
        assert(token.allowance(address(this), BOB) == 2);

        VM.expectEmit(true, true, false, true);
        emit IERC20.Approval(address(this), BOB, 0);
        assert(token.approve(BOB, 0));
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 0, 1));
        VM.prank(BOB);
        token.transferFrom(address(this), BOB, 1);
        assert(token.balanceOf(BOB) == 0);
        assert(token.allowance(address(this), BOB) == 0);
        assert(token.allowance(address(this), ALICE) == 1);
        VM.prank(ALICE);
        assert(token.transferFrom(address(this), ALICE, 1));
        assert(token.balanceOf(ALICE) == 1);
        assert(token.balanceOf(address(this)) == SUPPLY - 1);
    }

    function testSpenderCannotCombineAllowancesFromDifferentOwners() public {
        assert(token.transfer(ALICE, 2));
        assert(token.approve(BOB, type(uint256).max));
        VM.prank(ALICE);
        assert(token.approve(BOB, 1));

        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 1, 2));
        VM.prank(BOB);
        token.transferFrom(ALICE, BOB, 2);
        VM.prank(BOB);
        assert(token.transferFrom(ALICE, BOB, 1));
        assert(token.balanceOf(ALICE) == 1);
        assert(token.balanceOf(BOB) == 1);
        assert(token.balanceOf(address(this)) == SUPPLY - 2);
        assert(token.allowance(ALICE, BOB) == 0);
        assert(token.allowance(address(this), BOB) == type(uint256).max);
    }

    function testInsufficientBalanceRollsBackAllowance() public {
        assert(token.approve(BOB, SUPPLY + 1));
        VM.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(this), SUPPLY, SUPPLY + 1)
        );
        VM.prank(BOB);
        token.transferFrom(address(this), ALICE, SUPPLY + 1);
        assert(token.allowance(address(this), BOB) == SUPPLY + 1);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.balanceOf(ALICE) == 0);
    }

    function testFuzzHolderCanSpendExactlyTheirBalance(uint256 requested) public {
        uint256 balance = _bound(requested, SUPPLY);
        assert(token.transfer(ALICE, balance));
        VM.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, ALICE, balance, balance + 1)
        );
        VM.prank(ALICE);
        token.transfer(BOB, balance + 1);
        assert(token.balanceOf(ALICE) == balance);
        assert(token.balanceOf(BOB) == 0);

        VM.prank(ALICE);
        assert(token.transfer(BOB, balance));
        assert(token.balanceOf(ALICE) == 0);
        assert(token.balanceOf(BOB) == balance);
        assert(token.balanceOf(address(this)) == SUPPLY - balance);
        assert(token.totalSupply() == SUPPLY);
    }

    function testFuzzDelegatedTransferConservesSupply(uint256 requested, uint256 spent) public {
        uint256 limit = _bound(requested, SUPPLY);
        uint256 amount = _bound(spent, limit);
        VM.expectEmit(true, true, false, true);
        emit IERC20.Approval(address(this), BOB, limit);
        assert(token.approve(BOB, limit));

        VM.prank(BOB);
        assert(token.transferFrom(address(this), ALICE, amount));
        uint256 remaining = limit - amount;
        VM.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, remaining, remaining + 1)
        );
        VM.prank(BOB);
        token.transferFrom(address(this), ALICE, remaining + 1);
        assert(token.balanceOf(address(this)) == SUPPLY - amount);
        assert(token.balanceOf(ALICE) == amount);
        assert(token.allowance(address(this), BOB) == remaining);
        assert(token.totalSupply() == SUPPLY);
    }

    function testFuzzReturningTwoPaymentsDoesNotRestoreAllowance(uint256 requested, uint256 split) public {
        uint256 amount = 2 + _bound(requested, SUPPLY - 2);
        uint256 first = 1 + _bound(split, amount - 2);
        assert(token.approve(BOB, amount));
        VM.expectEmit(true, true, false, true);
        emit IERC20.Transfer(address(this), ALICE, first);
        VM.prank(BOB);
        assert(token.transferFrom(address(this), ALICE, first));
        assert(token.allowance(address(this), BOB) == amount - first);
        VM.prank(BOB);
        assert(token.transferFrom(address(this), ALICE, amount - first));
        assert(token.balanceOf(ALICE) == amount);
        assert(token.balanceOf(address(this)) == SUPPLY - amount);
        assert(token.allowance(address(this), BOB) == 0);

        VM.expectEmit(true, true, false, true);
        emit IERC20.Transfer(ALICE, address(this), amount);
        VM.prank(ALICE);
        assert(token.transfer(address(this), amount));
        VM.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, BOB, 0, 1));
        VM.prank(BOB);
        token.transferFrom(address(this), ALICE, 1);
        assert(token.balanceOf(ALICE) == 0);
        assert(token.balanceOf(BOB) == 0);
        assert(token.balanceOf(address(this)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }
}
