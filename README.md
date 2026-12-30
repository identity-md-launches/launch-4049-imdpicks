# IMDPicks (IMDPICKS)

[IMDPicks](src/IMDPicks.sol) is a fixed-supply ERC-20. Its constructor mints
**1,000,000,000 IMDPICKS** to the immediate deployer in a single call. The
mint emits a `Transfer` from the zero address. All transfers move the exact
amount requested, with no tax, burn or recipient callback.

## Deployment

| Parameter | Value |
| --- | --- |
| Target | Ethereum mainnet (chain ID 1) |
| Contract | `src/IMDPicks.sol:IMDPicks` |
| Constructor arguments | `[]` |
| ETH value | 0 |
| Name / symbol | `IMDPicks` / `IMDPICKS` |
| Decimals | 18 |
| Total supply in base units | `1000000000000000000000000000` |

The launch operator supplies the compiled creation bytecode to
`ProjectFactory.launchCustom`. The factory creates the token and therefore
receives the entire supply as `msg.sender`. Direct deployment from a wallet
would give that wallet the whole supply and bypass the launch distribution.

The factory handles the following allocations after construction.

| Destination | Share | IMDPICKS |
| --- | ---: | ---: |
| Swarm Merkle distributor | 10% | 100,000,000 |
| IMD liquidity pool budget | 80% | 800,000,000 |
| Requester at `0xff3e8d9ba776662ca6ed1420ee366afb436d2684` | 10% | 100,000,000 |

The launch operator is responsible for the manifest, independent review and
verification of the deployed code and allocation events. The launch uses IMD
at `0xd34a99bc0f67ae1bbd63c660e6d0b0dd03e263b7`, an opening market cap of
11,291 IMD, a 1.25% pool fee and tick spacing of 60. The launch system derives
the opening price. These parameters live outside the token.

## After launch

There are no settings, owner, upgrade mechanism or privileged accounts.
No one can mint again, burn, freeze or seize balances. Holders control
transfers and spender approvals. An approved spender can use `transferFrom`
up to its allowance. The maximum `uint256` allowance stays unlimited until
changed. Holders should approve only what they need and revoke unused
allowances with `approve(spender, 0)`.

## Build and test

Use Foundry with Solidity 0.8.26 installed. [foundry.toml](foundry.toml)
targets Cancun, enables the optimizer with 200 runs and sets
`bytecode_hash = "none"`. The required source files from
`@openzeppelin/contracts` 5.4.0 and their [MIT license](lib/openzeppelin-contracts/LICENSE)
are vendored under `lib/openzeppelin-contracts`. No package install, RPC,
wallet or network connection is needed to run the checks.

```sh
forge build
FOUNDRY_FUZZ_SEED=0x1b29fc10fcb6d35b3008bae12c621e8cc57786e1e6bfb2e8b89b3e4a15e5411a forge test
forge fmt --check
```

[The tests](test/IMDPicks.t.sol) check the CREATE2 mint and metadata, model
launch transfers and claims, and exercise holder and spender limits. The
round trip models the token side of a trade. The separate launch verifier
checks actual pool seeding and swaps with Uniswap v4.
