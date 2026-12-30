// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPicks} from "../src/IMDPicks.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

interface Vm {
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data) external;
    function expectRevert(bytes calldata revertData) external;
    function prank(address sender) external;
}

contract IMDPicksTest {
    Vm private constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 private constant SUPPLY = 10 ** 27;
    address private constant ALICE = address(0xA11CE);
    address private constant BOB = address(0xB0B);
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
        uint256 balance = requested % (SUPPLY + 1);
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
        uint256 limit = requested % (SUPPLY + 1);
        uint256 amount = spent % (limit + 1);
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
}
