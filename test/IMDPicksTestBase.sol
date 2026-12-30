// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

interface Vm {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function expectEmit(bool topic1, bool topic2, bool topic3, bool data) external;
    function expectRevert(bytes calldata revertData) external;
    function prank(address sender) external;
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
}

abstract contract IMDPicksTestBase {
    Vm internal constant VM = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    uint256 internal constant SUPPLY = 10 ** 27;
    address internal constant ALICE = address(0xA11CE);
    address internal constant BOB = address(0xB0B);

    function _bound(uint256 seed, uint256 maximum) internal pure returns (uint256) {
        return seed <= maximum ? seed : seed % (maximum + 1);
    }
}
