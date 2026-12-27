# Predict FWA (PFWA)

[PredictFWA](src/PredictFWA.sol) is a fixed-supply ERC-20 for Ethereum mainnet (chain ID 1).
The constructor mints all **1,000,000,000 PFWA** to its immediate caller (`msg.sender`)
in one operation. For this launch the caller is the IdentityMD factory.

| Deployment parameter | Value |
| --- | --- |
| Solidity contract | `src/PredictFWA.sol:PredictFWA` |
| Constructor arguments | None (`[]`) |
| ETH sent on deployment | 0 |
| Name / symbol | Predict FWA / PFWA |
| Decimals | 18 |
| Total supply in base units | `1000000000000000000000000000` |

PFWA uses ordinary ERC-20 transfers and allowances. The name implies no integration
with FWA V2. Transfers deliver the specified amount with no tax, burn or recipient
callback. There is no owner, upgrade mechanism, pause, blacklist or further minting.

## Launch responsibilities

The IdentityMD launch process prepares the manifest, verifies the build and deploys
through `ProjectFactory.launchCustom`. The factory distributes the supply after
construction. The token has no hardcoded distribution addresses or exemptions.

| Destination | Share | PFWA |
| --- | ---: | ---: |
| Swarm MerkleDistributor | 10% | 100,000,000 |
| PFWA/IMD pool allocation | 80% | 800,000,000 |
| Requester at `0xb978a2ebea607db5544e7243d629eabc08a860e2` | 10% | 100,000,000 |

The launch pairs PFWA with IMD (`0xd34a99bc0f67ae1bbd63c660e6d0b0dd03e263b7`).
The deployer derives the opening price from the 15,660 IMD market cap, supply and
currency order. The pool charges 1.25% (`12500`) and uses tick spacing `60`.

## After launch

The launch operator should verify the deployed source, the single mint event
and the factory's distribution. PFWA requires no initialization, settings or
ongoing administration. Holders manage their approvals. A maximum `uint256`
allowance stays in effect until changed. Use `approve(spender, 0)` to revoke it.
The token has no recovery function for assets sent to its own address.

## Local checks

Foundry uses Solidity 0.8.26, 200 optimizer runs and `bytecode_hash = "none"`.
The required [OpenZeppelin Contracts v5.4.0](https://github.com/OpenZeppelin/openzeppelin-contracts/tree/v5.4.0)
ERC-20 sources and [MIT license](lib/openzeppelin-contracts/LICENSE) are vendored
under `lib/openzeppelin-contracts/`. With the compiler installed, checks run offline.

```sh
forge build
FOUNDRY_FUZZ_SEED=0xf0ca193a769cf034e0250594b14f8b45a5d510c91447b3939ab0b4c9fdda8bc4 forge test
forge fmt --check
```

The [tests](test/PredictFWA.t.sol) check creation, metadata, exact transfers,
allowances and failed operations. They simulate the factory, distributor and pool
token movements locally. The launch verifier separately exercises Uniswap v4
pool initialization and swaps. Independent review remains a pre-launch step.
