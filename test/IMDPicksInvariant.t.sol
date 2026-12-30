// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPicks} from "../src/IMDPicks.sol";
import {IMDPicksTestBase} from "./IMDPicksTestBase.sol";

/// @dev All recipients belong to the actor set. The model uses only the initial
/// supply and the requested operations, never the token's reported balances.
contract IMDPicksHandler is IMDPicksTestBase {
    IMDPicks private immutable token;
    address[3] private actors;
    mapping(address => uint256) public expectedBalance;
    mapping(address => mapping(address => uint256)) public expectedAllowance;
    bool public unexpectedResult;

    constructor(IMDPicks token_, address[3] memory accounts) {
        token = token_;
        actors = accounts;
        address deployer = actors[0];
        expectedBalance[deployer] = SUPPLY;

        // Start with funded holders and both finite and unlimited approvals.
        _transfer(deployer, actors[1], SUPPLY / 10);
        _transfer(deployer, actors[2], SUPPLY / 2);
        _approve(deployer, actors[1], SUPPLY / 5);
        _approve(actors[1], actors[2], type(uint256).max);
        _approve(actors[2], deployer, 1);
    }

    function transfer(uint8 fromSeed, uint8 toSeed, uint256 seed) external {
        address from = _actor(fromSeed);
        _transfer(from, _actor(toSeed), _amount(seed, expectedBalance[from]));
    }

    function approve(uint8 ownerSeed, uint8 spenderSeed, uint256 seed) external {
        uint256 limit = seed;
        if (seed % 4 == 0) limit = 0;
        if (seed % 4 == 1) limit = type(uint256).max;
        if (seed % 4 == 2) limit = _bound(seed, SUPPLY);
        _approve(_actor(ownerSeed), _actor(spenderSeed), limit);
    }

    function transferFrom(uint8 ownerSeed, uint8 spenderSeed, uint8 toSeed, uint256 seed, bool overspend) external {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        address to = _actor(toSeed);
        uint256 balance = expectedBalance[owner];
        uint256 allowance = expectedAllowance[owner][spender];
        uint256 limit = balance < allowance ? balance : allowance;
        // One unit above the tighter bound must revert, leaving the entire ledger intact.
        uint256 amount = overspend ? limit + 1 : _amount(seed, limit);
        if (_call(spender, abi.encodeCall(token.transferFrom, (owner, to, amount)), !overspend)) {
            _move(owner, to, amount);
            if (allowance != type(uint256).max) expectedAllowance[owner][spender] -= amount;
        }
    }

    function _transfer(address from, address to, uint256 amount) private {
        if (_call(from, abi.encodeCall(token.transfer, (to, amount)), true)) _move(from, to, amount);
    }

    function _approve(address owner, address spender, uint256 limit) private {
        if (_call(owner, abi.encodeCall(token.approve, (spender, limit)), true)) {
            expectedAllowance[owner][spender] = limit;
        }
    }

    function _move(address from, address to, uint256 amount) private {
        if (from == to) return;
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    // Foundry can discard a reverting handler call. Preserve unexpected outcomes
    // for the invariant, including a token returning false on a valid operation.
    function _call(address sender, bytes memory data, bool shouldSucceed) private returns (bool) {
        VM.prank(sender);
        (bool ok, bytes memory result) = address(token).call(data);
        if (ok != shouldSucceed || (ok && keccak256(result) != keccak256(abi.encode(true)))) {
            unexpectedResult = true;
            return false;
        }
        return ok;
    }

    function _actor(uint8 seed) private view returns (address) {
        return actors[seed % actors.length];
    }

    function _amount(uint256 seed, uint256 limit) private pure returns (uint256) {
        if (seed % 5 == 0) return limit;
        if (seed % 5 == 1) return 0;
        if (seed % 5 == 2 && limit > 0) return 1;
        return _bound(seed, limit);
    }
}

/// forge-config: default.invariant.runs = 256
contract IMDPicksInvariantTest is IMDPicksTestBase {
    IMDPicks private token;
    IMDPicksHandler private handler;
    address[3] private actors;

    function setUp() public {
        token = new IMDPicks();
        actors = [address(this), ALICE, BOB];
        handler = new IMDPicksHandler(token, actors);
    }

    // Target only the handler so every randomized action goes through the model.
    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariant_fixedSupplyEqualsSumOfBalances() public view {
        uint256 sum;
        for (uint256 i; i < actors.length; ++i) {
            sum += token.balanceOf(actors[i]);
        }
        assert(sum == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
        assert(token.balanceOf(address(0)) == 0);
    }

    function invariant_balancesAndAllowancesMatchAuthorizedOperations() public view {
        assert(!handler.unexpectedResult());
        for (uint256 i; i < actors.length; ++i) {
            address owner = actors[i];
            assert(token.balanceOf(owner) == handler.expectedBalance(owner));
            for (uint256 j; j < actors.length; ++j) {
                address spender = actors[j];
                assert(token.allowance(owner, spender) == handler.expectedAllowance(owner, spender));
            }
        }
    }

    /// @dev After each sequence every holder must still be able to move their full balance.
    function afterInvariant() public {
        for (uint256 i; i < actors.length; ++i) {
            address holder = actors[i];
            uint256 amount = token.balanceOf(holder);
            VM.prank(holder);
            assert(token.transfer(address(handler), amount));
            assert(token.balanceOf(holder) == 0);
        }
        assert(token.balanceOf(address(handler)) == SUPPLY);
        assert(token.totalSupply() == SUPPLY);
    }
}
