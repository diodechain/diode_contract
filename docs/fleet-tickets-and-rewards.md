# Diode Fleet Contracts, Tickets, Node Registration & Epoch Rewards

This document reviews how Diode's smart contracts coordinate **fleet contracts**, **client-signed service tickets**, **node registration**, and **epoch-based reward settlement**. All behavior, formulas, line references, and caveats are derived directly from the Solidity contracts, Foundry tests, and deployment manifests in this repository.

---

## 1. Executive Summary

Diode uses **off-chain bandwidth and connection metering with periodic on-chain settlement**:

1. A **Fleet** is represented by a smart contract implementing `IFleetContract`. It defines two roles:
   - an **Operator**, who maintains the fleet's client device allowlist (`DeviceAllowlist`).
   - an **Accountant**, who stakes ERC-20 `DIODE` tokens into the registry on behalf of the fleet, requests unstakes, and withdraws unlocked stake.
2. During a **30-day epoch `E`**, allowlisted **Clients (devices)** send traffic through **Relay Nodes** and sign cumulative off-chain service tickets recording total connections and bytes relayed.
3. During the **next epoch `E+1`**, relay nodes submit each client's highest-scoring ticket for epoch `E` to `DiodeRegistryLight`. On-chain verification checks the client's ECDSA signature, verifies `DeviceAllowlist(client) == true`, and records only the monotonic score increase.
4. Once **epoch `E+2`** begins, the first `SubmitTicket` call (or an explicit `EndEpoch` / `EndEpochForFleet` call) settles the fleet's accumulated activity: **1% of the fleet's active `currentBalance`** is deducted, a **Foundation tax** (default 1% of that 1%, i.e., 0.01% of fleet stake) is reserved, and the remainder is credited to relay nodes proportionally to their score. Rounding dust goes to the Foundation.
5. Relay nodes, fleet accountants, and the Foundation each pull their ERC-20 balances via `RelayWithdraw`, `ContractWithdraw`, and `FoundationWithdraw`.

### Two Contract Generations

| Generation | Networks | Core Contracts | Status |
|---|---|---|---|
| **Current Multi-Chain Architecture** | Moonbeam, Base | `DiodeRegistryLight` (v115 Base / v114 Moonbeam) + `DiodeNodeRegistry` (v104) + `FleetContractFactory` / `FleetContractUpgradeable` (v400) + ERC-20 `DiodeToken` | Active production architecture (primary focus of this doc) |
| **Legacy L1 Architecture** | Diode L1 | `DiodeRegistry` + `DiodeStake` (native coin, block-based epochs, miner `blockReward()` hook) | Legacy (compared in [Section 8](#8-legacy-diode-l1-vs-current-architecture)) |

---

## 2. System Architecture & Deployed Contracts

### Contract & Actor Topology

```mermaid
flowchart LR
    Creator["Fleet Creator"]
    Operator["Fleet Operator"]
    Accountant["Fleet Accountant"]
    Client["Client (Device)"]
    Node["Relay Node"]
    Foundation["Foundation Safe / MultiSig"]

    Factory["FleetContractFactory"]
    FleetProxy["Fleet Proxy8 (IFleetContract)"]
    FleetImpl["FleetContractUpgradeable (v400)"]
    Registry["DiodeRegistryLight (v115)"]
    NodeReg["DiodeNodeRegistry (v104)"]
    Token["DiodeToken (ERC-20)"]

    Creator -->|"CreateFleetContract(operator, accountant)"| Factory
    Factory -->|"deploys Proxy8 + initialize()"| FleetProxy
    FleetProxy -.->|"delegatecall"| FleetImpl

    Operator -->|"SetDeviceAllowlist / AddDeviceBatch / RemoveDeviceBatch"| FleetProxy
    Accountant -->|"approve(registry, amount)"| Token
    Accountant -->|"ContractStake / ContractUnstake / ContractWithdraw"| Registry

    Client <-->|"Relayed traffic + cumulative signed tickets"| Node
    Node -->|"SubmitTicket / SubmitTicketRaw"| Registry
    Registry -->|"reads DeviceAllowlist(client)"| FleetProxy
    Registry -->|"reads Accountant() for stake/unstake/withdraw"| FleetProxy

    Node -->|"RelayWithdraw(nodeAddress)"| Registry
    Registry -->|"safeTransfer(nodeAddress, reward)"| Token

    Node -->|"registerNode / unstakeNode (decoupled)"| NodeReg
    NodeReg -.->|"NOT queried by DiodeRegistryLight"| Registry

    Foundation -->|"SetFoundationTax / SetByteScore / SetConnectionScore"| Registry
    Foundation -->|"FoundationWithdraw()"| Registry
    Registry -->|"safeTransfer(Foundation, tax + dust)"| Token
```

> [!NOTE]
> `DiodeNodeRegistry` is completely decoupled from `DiodeRegistryLight`. It serves as a standalone on-chain node staking and discovery registry (supporting `ChangeTracker` and stake-threshold queries), while `DiodeRegistryLight` neither verifies node registration nor routes payouts through a node's `accountant`.

### Core Contracts Reference

| File | Contract / Interface | Role |
|---|---|---|
| [`contracts/IFleetContract.sol`](../contracts/IFleetContract.sol) | `IFleetContract`, `IConsoleFleetContract` | Minimal registry interface (`Accountant`, `DeviceAllowlist`, deprecated `deviceWhitelist`) and console management interface |
| [`contracts/FleetContractUpgradeable.sol`](../contracts/FleetContractUpgradeable.sol) | `FleetContractUpgradeable` (v400) | Standard upgradeable fleet with enumerable allowlist (`Set.Data _allowlistSet`), batch add/remove, and pagination |
| [`contracts/FleetContractFactory.sol`](../contracts/FleetContractFactory.sol) | `FleetContractFactory` (v110) | Deploys `Proxy8` fleet proxies, calls `initialize(_operator, _accountant)`, and indexes fleets by creator/operator/accountant |
| [`contracts/FleetContract.sol`](../contracts/FleetContract.sol) | `FleetContract` | Non-upgradeable baseline fleet contract (mapping-only allowlist) |
| [`contracts/ManagableFleetContract.sol`](../contracts/ManagableFleetContract.sol) | `ManagableFleetContract` | Earlier enumerable subclass of `FleetContract` (`DeviceList()`) |
| [`contracts/DevFleetContract.sol`](../contracts/DevFleetContract.sol) | `DevFleetContract` (v110) | Open dev/public fleet where `DeviceAllowlist` unconditionally returns `true` |
| [`contracts/ZTNAPerimeterContract.sol`](../contracts/ZTNAPerimeterContract.sol) | `ZTNAPerimeterContract` (v806) | Oasis Sapphire ZTNA perimeter inheriting `FleetContractUpgradeable`; defaults `"fleet"` property to `0x6000000000000000000000000000000000000000` |
| [`contracts/DiodeRegistryLight.sol`](../contracts/DiodeRegistryLight.sol) | `DiodeRegistryLight` (v115) | Current ERC-20 ticket verification, fleet staking, epoch rollover, and reward settlement registry |
| [`contracts/DiodeNodeRegistry.sol`](../contracts/DiodeNodeRegistry.sol) | `DiodeNodeRegistry` (v104) | Standalone node registration, staking, and discovery registry |
| [`contracts/DiodeToken.sol`](../contracts/DiodeToken.sol) | `DiodeToken` | ERC-20 `DIODE` token used for staking and reward payouts on Moonbeam and Base |
| [`contracts/DiodeRegistry.sol`](../contracts/DiodeRegistry.sol) | `DiodeRegistry` | Legacy Diode L1 registry (block-based epochs, native coin, miner `blockReward()`) |
| [`contracts/DiodeStake.sol`](../contracts/DiodeStake.sol) | `DiodeStake` | Legacy timelocked native-coin staking base class inherited by `DiodeRegistry` |
| [`contracts/deps/Utils.sol`](../contracts/deps/Utils.sol) | `Utils` | `addressToBytes32`, `bytes32ToAddress`, and `bytes32Hash` (`keccak256(abi.encodePacked(_src))`) |

### Deployed Addresses Summary

From [`deployments/base.md`](../deployments/base.md), [`deployments/moonbeam.md`](../deployments/moonbeam.md), and [`deployments/diode_l1.md`](../deployments/diode_l1.md):

| Component | Base | Moonbeam | Diode L1 (Legacy) |
|---|---|---|---|
| **Foundation** | `0x3F3CD5038e4ebDf9dDA2332b89520Ae408424006` (Safe) | `0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704` (MultiSig) | `0x1000000000000000000000000000000000000000` (MultiSig) |
| **DiodeToken (Proxy)** | `0x2bDC3e3441Dd5540eA50920C158405Ccd5727De2` (v1 `0x65a7d19e2b2de17eb7121086202ff3b0aec4a874`) | `0x434116a99619f2B465A137199C38c1Aab0353913` (v1 shanghai `0x0c18B27a73722D80944DCA7cB0F2711D4bF28318`) | Native coin |
| **Registry (Proxy / Impl)** | `0xfbfAF5BfF947869490C05d949c1BA5e260D6bd6E` (v115 `0x2Bb7fF613bDB8750BA78f9c8D0D67211c5861C10`) | `0xD78653669fd3df4dF8F3141Ffa53462121d117a4` (v114 `0xfD52Af8B15BB3D6b86460C6332A6eea1bc1f14b6`) | `0x5000000000000000000000000000000000000000` (`DiodeRegistry`) |
| **FleetContractFactory** | `0x458b0bd5e346F9C64D07cb275f134E25B310Aa3D` (v110) | `0xa21D0a54dFee3Ff4B9f82959C09B538863744839` | — |
| **FleetContractUpgradeable** | `0x86f282834abbaaa082b4a9b472239487a42f3871` (v400) | `0x03309D8Ac093bf3F64a825B1D49D3fce48436427` (v400) | `0x3a887beeeee533a6799C0C9ac6fC69c022B57f4C` (v1) |
| **DevFleetContract** | `0x5c6ED819886b77017baAf81ef0E7abEAcb17bD1D` (v110 `0x9B24EfcCBace6C485aC5E5F823D25EAFfB616A65`) | `0x8aFe08d333f785C818199a5bdc7A52ac6Ffc492A` (v110 `0x75637505b914eC9C6e9B8eDe383605cD117b0C99`) | `0x6000000000000000000000000000000000000000` |
| **CollabFleet (Proxy)** | — | `0x0d3b95b38846Fa77997e3A56ff06aBDcd4D5d902` | — |
| **DiodeNodeRegistry (Proxy)** | `0xBC7a66a80E760dD0D84f6e39Df6cfD937C6c94F6` (v104 `0x58aaa43434e147F4EE076fae8804abA1bf1d802b`) | `0xc4b466f63c0A31302Bc8A688A7c90e1199Bb6f84` (v104 `0xf41Ff13966cD1c38dED4705fEeCF7b106Ee62e0e`) | — |

---

## 3. Fleet Creation, Allowlisting, Registration & Staking

### Fleet Contract Interface (`IFleetContract` & `IConsoleFleetContract`)

`DiodeRegistryLight` interacts with fleet contracts exclusively through `IFleetContract`:

```solidity
interface IFleetContract {
    function Accountant() external view returns (address);
    function DeviceAllowlist(address _client) external view returns (bool);
    function deviceWhitelist(address _client) external view returns (bool); // deprecated alias
}
```

Management tooling (such as the Diode Console) uses `IConsoleFleetContract`, implemented by `FleetContractUpgradeable` (v400):

- `SetDeviceAllowlist(address _client, bool _value)` — single update (only `operator`).
- `AddDeviceBatch(address[] _clients)` / `RemoveDeviceBatch(address[] _clients)` — idempotent batch updates (only `operator`).
- `GetDeviceCount()` / `GetDeviceList(uint256 offset, uint256 limit)` — paginated enumeration backed by `Set.Data _allowlistSet`.
- `transferOperator(address payable _newOperator)` — updates **both** `operator` and `accountant` to `_newOperator` (`contracts/FleetContractUpgradeable.sol:110-114`).

### Fleet Variants

- **Standard Fleet (`FleetContractFactory` -> `Proxy8` -> `FleetContractUpgradeable`)**:
  `CreateFleetContract(_operator, _accountant)` deploys a new `Proxy8` pointing at `fleetContractImplementation`, setting `msg.sender` as the proxy's upgrade owner (`OWNER_SLOT`), and calls `initialize(_operator, _accountant)`. The factory records the fleet address in `creatorToFleetContract`, `operatorToFleetContract`, and `accountantToFleetContract`.
- **Open Dev Fleet (`DevFleetContract` v110)**:
  Overrides `DeviceAllowlist(address)` to unconditionally return `true` (`contracts/DevFleetContract.sol:21-23`), allowing any client address to generate accepted tickets.
- **ZTNA Perimeter (`ZTNAPerimeterContract` v806)**:
  Deployed on Oasis Sapphire; inherits `FleetContractUpgradeable` and adds users, groups, devices, tags, and properties. When `getPropertyValue(deviceId, "fleet")` finds no device/tag/default override, it returns `DEFAULT_FLEET_VALUE = "0x5c6ED819886b77017baAf81ef0E7abEAcb17bD1D"` (Base `DevFleetContract` proxy, `contracts/ZTNAPerimeterContract.sol:116`; legacy deployments previously defaulted to Diode L1's `0x6000000000000000000000000000000000000000`).

### Lazy Fleet Registration

`DiodeRegistryLight` has **no explicit `registerFleet()` function**. A fleet is lazily registered (`fleet.exists = true` and pushed onto `fleetArray`) on whichever happens first:

1. `ContractStake(IFleetContract _fleet, uint256 amount)` (`contracts/DiodeRegistryLight.sol:154-166`), or
2. `SubmitTicket(...)` targeting `_fleet` (`contracts/DiodeRegistryLight.sol:463-466`).

### Staking, Unstaking & Withdrawal Flow

All stake management calls require `msg.sender == _fleet.Accountant()`:

1. **Stake (`ContractStake`)**: After ERC-20 `approve`, pulls `amount` via `SafeERC20.safeTransferFrom` and immediately credits `fleet.currentBalance += amount`. There is **no deposit timelock**.
2. **Request Unstake (`ContractUnstake`)**: Requires `fleet.exists == true` and sets (overwrites) `fleet.withdrawRequestSize = amount`. Funds remain in `currentBalance` and remain subject to that epoch's 1% reward deduction if traffic is settled.
3. **Epoch Settlement (`EndEpochForFleet`)**:
   - First deducts `reward = fleet.currentBalance / 100` (if `act.score > 0`).
   - Next moves `min(fleet.withdrawRequestSize, remaining currentBalance)` from `currentBalance` to `fleet.withdrawableBalance`.
   - Resets `fleet.withdrawRequestSize = 0`.
4. **Withdraw (`ContractWithdraw`)**: Transfers the entire `fleet.withdrawableBalance` to `msg.sender` (the `Accountant()`) and sets it to `0`.

```mermaid
stateDiagram-v2
    [*] --> AccountantWallet: "Accountant holds DIODE"
    AccountantWallet --> ActiveStake: "ContractStake(fleet, amount) (no timelock)"
    ActiveStake --> ActiveStake: "Top up stake (ContractStake)"
    ActiveStake --> PendingUnstake: "ContractUnstake(fleet, amount) (overwrites withdrawRequestSize)"
    PendingUnstake --> ActiveStake: "ContractUnstake(fleet, 0) (cancel)"
    ActiveStake --> EpochSettlement: "EndEpochForFleet() (epoch rolled over)"
    PendingUnstake --> EpochSettlement: "EndEpochForFleet() (epoch rolled over)"
    EpochSettlement --> RewardPool: "1% of currentBalance (only if fleetScore > 0)"
    EpochSettlement --> WithdrawableBalance: "min(withdrawRequestSize, remaining currentBalance)"
    EpochSettlement --> ActiveStake: "Remaining currentBalance stays staked"
    RewardPool --> RelayAndFoundation: "Net rewards -> relayRewards; tax + dust -> Foundation"
    WithdrawableBalance --> AccountantWallet: "ContractWithdraw(fleet)"
```

---

## 4. Node Registration (`DiodeNodeRegistry`) & Decoupling

`DiodeNodeRegistry` (v104, [`contracts/DiodeNodeRegistry.sol`](../contracts/DiodeNodeRegistry.sol)) manages a registry of staked node addresses:

| Function | Access Control | Behavior |
|---|---|---|
| `registerNode(_nodeAddress, _accountant, _stake)` | `msg.sender == _nodeAddress` | Requires `_stake + node.stake >= minimumStake` (initialized to `0`). Pulls ERC-20 `DIODE` if `_stake > 0`, sets `node.accountant`, adds `_nodeAddress` to `nodesSet`, and updates `ChangeTracker`. |
| `unstakeNode(_nodeAddress)` | `msg.sender == _nodeAddress` or `node.accountant` | Transfers **full** `node.stake` to `node.accountant`, sets `node.stake = 0`, and updates `ChangeTracker`. Leaves `_nodeAddress` in `nodesSet`. |
| `getNodes()` | View | Returns all addresses in `nodesSet` (including nodes with `stake == 0`). |
| `getNodesAbove(uint256 stake)` | View | Returns addresses with `nodes[node].stake >= stake`. |
| `change_tracker()` | View | Monotonic version/block marker (inherited from `ChangeTracker`) for incremental off-chain syncing. |

### Decoupling from Reward Payouts

- `DiodeRegistryLight` **never reads `DiodeNodeRegistry`**.
- Any `nodeAddress` named in a valid client-signed ticket accrues rewards in `relayRewards[nodeAddress].reward`, regardless of whether that node is registered or staked in `DiodeNodeRegistry`.
- `RelayWithdraw(address nodeAddress)` (`contracts/DiodeRegistryLight.sol:187-196`) is **permissionless** (anyone can trigger it) and always transfers the ERC-20 reward directly to **`nodeAddress`**, *not* to `nodes[nodeAddress].accountant` in `DiodeNodeRegistry`.

---

## 5. Client Ticket Specification & Scoring Mechanics

### Signed Ticket Payload (7 Words)

For `DiodeRegistryLight.SubmitTicket`, the client constructs a 7-element `bytes32[]` array (`contracts/DiodeRegistryLight.sol:343-350`):

| Index | Solidity Expression | Encoding | Meaning |
|---|---|---|---|
| `0` | `bytes32(block.chainid)` | `uint256` left-padded | Prevents cross-chain replay (e.g., Moonbeam vs Base) |
| `1` | `bytes32(epoch)` | `uint256` left-padded | Collection epoch `floor(block.timestamp / 2_592_000)` |
| `2` | `Utils.addressToBytes32(address(fleetContract))` | `address` left-padded | Target fleet contract address |
| `3` | `Utils.addressToBytes32(nodeAddress)` | `address` left-padded | Relay node that earns credit for this traffic |
| `4` | `bytes32(totalConnections)` | `uint256` left-padded | Cumulative connection count for this `(epoch, fleet, node, client)` |
| `5` | `bytes32(totalBytes)` | `uint256` left-padded | Cumulative bytes relayed for this `(epoch, fleet, node, client)` |
| `6` | `localAddress` | raw `bytes32` | Client-chosen local address / session metadata |

- **Digest**: `Utils.bytes32Hash(message)` = `keccak256(abi.encodePacked(message))` — **224 packed bytes** with **no** EIP-191 (`"\x19Ethereum Signed Message:\n"`) prefix.
- **Signature**: raw secp256k1 ECDSA passed as `bytes32[3] signature = [r, s, bytes32(uint256(v))]` where `v ∈ {27, 28}`. The contract recovers `client = ecrecover(digest, uint8(uint256(signature[2])), signature[0], signature[1])`.

### Batch Submission Format (`SubmitTicketRaw`)

`SubmitTicketRaw(bytes32[] calldata _connectionTicket)` (`contracts/DiodeRegistryLight.sol:306-324`) accepts a flat array whose length must be a non-zero multiple of **9**. Each 9-word slice represents one ticket:

```
[0] epoch
[1] fleetContract    (address left-padded to 32 bytes)
[2] nodeAddress      (address left-padded to 32 bytes)
[3] totalConnections
[4] totalBytes
[5] localAddress
[6] sig r
[7] sig s
[8] sig v            (27 or 28 left-padded to 32 bytes)
```

### Scoring & Monotonic Deduplication

When `SubmitTicket` succeeds (`contracts/DiodeRegistryLight.sol:453-488`):

```solidity
score = totalConnections * connectionScore + totalBytes * byteScore;
```

Default weights initialized in `initialize()` (`contracts/DiodeRegistryLight.sol:145-152`, Foundation-configurable):
- `connectionScore = 1024`
- `byteScore = 1`
(1 connection is weighted identically to 1 KiB of traffic.)

- **Storage Bucket**:
  ```solidity
  fleetStats[fleet].epochActivity[currentEpoch].nodes[node].clients[client].score
  ```
  > [!IMPORTANT]
  > The bucket key is **`currentEpoch`** (the **submission epoch `E+1`**), **not** the ticket's signed `epoch` field (**collection epoch `E`**). Querying historical activity via `GetClientScoreForEpoch(fleet, epoch, node, client)` or `GetNodeForEpoch(fleet, epoch, node)` requires passing the submission epoch `E+1`.
- **Monotonic Delta Rule**: Only if `score > client.score` does the contract add `delta = score - client.score` to `client.score`, `act.nodeScores[nodeIdx - 1]`, and `act.score`. Duplicate or lower-scoring tickets are **silently accepted as no-ops** (no revert), keeping batch submissions resilient.
- **Deduplication Key**: `(fleet, submissionEpoch, node, client)`. The `localAddress` field is covered by the signature but is **not** part of the storage key.

---

## 6. Epoch-to-Epoch Lifecycle & Reward Distribution

### Epoch Clock

```solidity
uint64 public constant SecondsPerEpoch = 2_592_000; // 30 days
function Epoch() public view returns (uint256) {
    return block.timestamp / SecondsPerEpoch;
}
```

### 3-Stage Overlapping Pipeline

Each reward batch passes through three consecutive epochs (`COLLECT` -> `SUBMIT` -> `SETTLE & PAYOUT`), with settlement triggered lazily by the first `SubmitTicket` of the new epoch (or explicitly via `EndEpoch` / `EndEpochForFleet`):

```mermaid
flowchart LR
    subgraph E0["Epoch E"]
        A1["Batch A: COLLECT (off-chain traffic & tickets)"]
    end
    subgraph E1["Epoch E+1"]
        A2["Batch A: SUBMIT (SubmitTicket for E)"]
        B1["Batch B: COLLECT (off-chain traffic & tickets)"]
    end
    subgraph E2["Epoch E+2"]
        A3["Batch A: SETTLE & PAYOUT (triggered by 1st submit or EndEpochForFleet)"]
        B2["Batch B: SUBMIT (SubmitTicket for E+1)"]
        C1["Batch C: COLLECT (off-chain traffic & tickets)"]
    end
    subgraph E3["Epoch E+3"]
        A4["Batch A: WITHDRAW (RelayWithdraw / FoundationWithdraw)"]
        B3["Batch B: SETTLE & PAYOUT"]
        C2["Batch C: SUBMIT (SubmitTicket for E+2)"]
    end

    A1 --> A2 --> A3 --> A4
    B1 --> B2 --> B3
    C1 --> C2
```

### End-to-End Sequence Across One Batch

```mermaid
sequenceDiagram
    participant C as Client (Device)
    participant N as Relay Node
    participant F as FleetContract
    participant R as DiodeRegistryLight
    participant T as DiodeToken (ERC-20)
    participant FD as Foundation

    Note over C,N: Epoch E (COLLECT — off-chain)
    C->>N: Connect & send traffic (fleet = F)
    N-->>F: Optional pre-check: DeviceAllowlist(C)
    N-->>R: Optional pre-check: GetFleet(F).currentBalance
    C->>N: Signed cumulative tickets (chainid, E, F, N, conns, bytes, localAddr)
    Note over N: Retain only highest-score ticket per (E, F, C)

    Note over N,R: Epoch E+1 (SUBMIT — strict 1-epoch window)
    N->>R: SubmitTicket(E, F, N, conns, bytes, localAddr, sig)
    R->>R: Verify E + 1 == currentEpoch & (conns | bytes) != 0
    R->>R: ecrecover client address C
    R->>F: DeviceAllowlist(C)
    F-->>R: true
    R->>R: Record delta into epochActivity[E+1].nodes[N].clients[C]

    Note over N,R: Epoch E+2 (SETTLE & PAYOUT — lazy or explicit)
    N->>R: First SubmitTicket(E+1, ...) OR EndEpochForFleet(F)
    R->>R: doEndEpoch() advances currentEpoch to E+2
    R->>R: EndEpochForFleet(F) settles epochActivity[E+1]
    R->>R: Deduct 1% of currentBalance (if score > 0)
    R->>R: Process withdrawRequestSize -> withdrawableBalance
    R->>R: Credit relayRewards[N] and foundationWithdrawableBalance

    Note over N,FD: Epoch E+2+ (WITHDRAW — pull model)
    N->>R: RelayWithdraw(N)
    R->>T: safeTransfer(N, relayReward)
    FD->>R: FoundationWithdraw()
    R->>T: safeTransfer(Foundation, tax + dust)
```

### Exact Settlement Math (`EndEpochForFleet`)

Implemented in `contracts/DiodeRegistryLight.sol:234-286`:

Let:
- `B = fleet.currentBalance`
- `S_fleet = act.score` (sum of all `nodeScore_i` recorded in `fleet.epochActivity[settleEpoch]`)
- `W = fleet.withdrawRequestSize`
- `taxRate = foundationTaxRate` (default `1`)

1. **If `S_fleet == 0` (no submitted traffic in the settling bucket)**:
   - `reward = 0`
   - `foundationTax = 0`
   - Fleet stake is **not** reduced. Pending unstake `W` still moves `min(W, B)` into `withdrawableBalance`, and `W` resets to `0`.
2. **If `S_fleet > 0`**:
   ```
   reward         = B / 100                                     (1% of active stake)
   foundationTax  = (reward * taxRate) / 100                    (default: 1% of reward = 0.01% of B)
   B_after_reward = B - reward
   unlocked       = min(W, B_after_reward)
   withdrawableBalance += unlocked
   currentBalance       = B_after_reward - unlocked
   withdrawRequestSize  = 0

   netRelayPool   = reward - foundationTax
   value_i        = (netRelayPool * nodeScore_i) / S_fleet      (for each relay i; integer floor)
   totalPaid      = sum(value_i)
   foundationWithdrawableBalance += foundationTax + (netRelayPool - totalPaid)
   ```

Every unit of integer-division truncation dust (`netRelayPool - totalPaid`) goes to `foundationWithdrawableBalance`, guaranteeing exact ERC-20 conservation: `sum(relayRewards) + foundationWithdrawableBalance + sum(currentBalance) + sum(withdrawableBalance) == Token.balanceOf(registry)`.

#### Worked Examples

**Example 1 — Standard 2-relay split (`B = 100,000`, `taxRate = 1`, `relay1 = 7,500`, `relay2 = 2,500`)**:
- `reward = 100,000 / 100 = 1,000`
- `foundationTax = (1,000 * 1) / 100 = 10`
- `netRelayPool = 1,000 - 10 = 990`
- `relay1` credited: `(990 * 7,500) / 10,000 = 742`
- `relay2` credited: `(990 * 2,500) / 10,000 = 247`
- `totalPaid = 742 + 247 = 989` (1 unit rounding dust)
- `foundationWithdrawableBalance += 10 + (990 - 989) = 11`
- `fleet.currentBalance` becomes `99,000`

**Example 2 — Small-stake rounding dust (matches `testReward_2_relays` in [`test/DiodeRegistryLight_test.sol`](../test/DiodeRegistryLight_test.sol))**:
- `B = 1,100`, 2 equal relays (`nodeScore_1 = nodeScore_2 = 3,077`, `S_fleet = 6,154`), `taxRate = 1`
- `reward = 1,100 / 100 = 11`
- `foundationTax = (11 * 1) / 100 = 0`
- `netRelayPool = 11`
- Each relay credited: `(11 * 3,077) / 6,154 = 5` (`totalPaid = 10`)
- Dust to Foundation: `11 - 10 = 1`
- `fleet.currentBalance` becomes `1,089` (`1,089 + 5 + 5 + 1 = 1,100`)

### Skipped-Epoch Resilience

Because v112+ store activity inside `epochActivity[epoch]` rather than overwriting a single struct:
- If tickets are submitted in epoch `E+1`, and **no** transaction touches the fleet during epoch `E+2`, the fleet's bucket `epochActivity[E+1]` remains untouched.
- When `EndEpochForFleet(F)` finally runs in epoch `E+3`, `settleEpoch = fleet.currentEpoch = E+1`, so it settles the `E+1` traffic once, deducts **1%** once (not 2%), and advances `fleet.currentEpoch` directly to `E+3`.

---

## 7. Expected Actor Workflows

### Clients (Devices)

- **Setup**: Ensure the device address is allowlisted on its target fleet contract (`DeviceAllowlist(client) == true`).
- **During every epoch `E`**:
  1. Compute `epoch = floor(unix_timestamp / 2_592_000)` and target `chainId`.
  2. Maintain monotonically increasing cumulative counters `(totalConnections, totalBytes)` per `(epoch, fleet, node)`.
  3. Sign the 7-word packed `keccak256` payload (no EIP-191 prefix) using the device's secp256k1 private key and send `(epoch, fleet, node, totalConnections, totalBytes, localAddress, r, s, v)` to the relay node.
  4. Reset cumulative counters at the start of epoch `E+1`.
  5. Avoid sharing one client keypair simultaneously across multiple devices on the same `(fleet, node)`, because `localAddress` is not part of the deduplication key.

### Relay Nodes

- **Setup (Optional / Discovery)**: Optionally register in `DiodeNodeRegistry.registerNode(nodeAddress, accountant, stake)` so clients and operators can discover the node. Remember rewards are paid to `nodeAddress`, not `accountant`.
- **During epoch `E` (off-chain acceptance checks before relaying)**:
  1. Verify the ticket's `chainId` and `epoch == currentEpoch`.
  2. Verify the signature recovers an address `client` with `fleet.DeviceAllowlist(client) == true` (for non-`DevFleetContract` fleets, avoid relaying for invalid signatures).
  3. Check `DiodeRegistryLight.GetFleet(fleet).currentBalance > 0` (and account for any `withdrawRequestSize`) so the fleet can actually fund rewards.
  4. Verify the new ticket's `score = totalConnections * connectionScore + totalBytes * byteScore` exceeds the previously held ticket for `(E, fleet, client)`.
  5. Persist only the single highest-scoring ticket per `(E, fleet, client)`.
- **During epoch `E+1` (submission window)**:
  1. Submit retained tickets for epoch `E` via `SubmitTicket` or batched `SubmitTicketRaw`.
  2. Do **not** wait past the end of epoch `E+1`; once `block.timestamp / 2_592_000 == E+2`, epoch `E` tickets permanently revert with `"Wrong epoch"`.
- **During epoch `E+2` and later (settlement & withdrawal)**:
  1. If no new `SubmitTicket` triggers settlement for `fleet`, call `EndEpoch()` (if needed) and `EndEpochForFleet(fleet)`.
  2. Pull accumulated rewards via `RelayWithdraw(nodeAddress)` (permissionless; funds go to `nodeAddress`).

### Fleet Operators & Accountants

- **Initial setup**:
  1. Deploy a fleet via `FleetContractFactory.CreateFleetContract(operator, accountant)` (or use an existing `FleetContractUpgradeable` / `ZTNAPerimeterContract`).
  2. **Operator**: Populate client devices with `SetDeviceAllowlist` or `AddDeviceBatch`. Remove compromised/retired devices promptly with `RemoveDeviceBatch` (note: revoking a device blocks future `SubmitTicket` submissions for that device, including tickets already signed during epoch `E` that have not yet been submitted in `E+1`).
  3. **Accountant**: Call `DiodeToken.approve(registry, amount)` and `DiodeRegistryLight.ContractStake(fleet, amount)`.
- **Ongoing epoch management**:
  - Monitor `GetFleet(fleet).currentBalance`. Each active epoch deducts **1%** of the remaining balance (geometric decay; idle epochs with zero submitted tickets deduct 0%).
  - To exit or reduce stake, call `ContractUnstake(fleet, amount)` **before** the end of the current epoch (overwrites any previous `withdrawRequestSize`; `0` cancels).
  - After the next epoch begins and `EndEpochForFleet(fleet)` runs, call `ContractWithdraw(fleet)` to claim `withdrawableBalance`.

---

## 8. Legacy Diode L1 vs Current Architecture

| Feature | Legacy `DiodeRegistry` + `DiodeStake` (Diode L1) | Current `DiodeRegistryLight` v115 (Base) / v114 (Moonbeam) |
|---|---|---|
| **Currency** | Native coin (`msg.value` / `.transfer`) | ERC-20 `DiodeToken` (`SafeERC20`) |
| **Epoch Clock** | Block-based: `BlocksPerEpoch = 40320` (~7 days at 15s/block target; comment says ~1 month) | Time-based: `SecondsPerEpoch = 2_592_000` (30 days) |
| **Ticket Payload** | 6 words: `[blockhash(blockHeight), fleet, node, totalConnections, totalBytes, localAddress]` | 7 words: `[chainid, epoch, fleet, node, totalConnections, totalBytes, localAddress]` |
| **Submission Window** | `blockHeight / BlocksPerEpoch == currentEpoch - 1` | `epoch + 1 == currentEpoch` |
| **Allowlist Method** | `IFleetContract.deviceWhitelist(client)` | `IFleetContract.DeviceAllowlist(client)` |
| **Fleet Stake Model** | **Inflationary**: 1% of fleet stake distributed *without* deducting from fleet stake | **Self-funded**: 1% deducted from `fleet.currentBalance` each active epoch |
| **Stake / Unstake Timelock** | `StakeWaitingTime = 175200` blocks (~30 days) for both stake & unstake | No stake timelock; unstake settles at next `EndEpochForFleet` |
| **Node / Miner Cap** | Reward capped at `max(minerStake, MinBlockRewards)` where `MinBlockRewards = 0.001 ether` | No cap; `DiodeNodeRegistry` is decoupled |
| **Foundation Share** | 10% of block reward + fees (`BlockReward = 0.001 ether`) | `foundationTaxRate`% (default 1%) of fleet reward + rounding dust |
| **Settlement Trigger** | `onlyMiner` calls `blockReward()` every block | Permissionless lazy trigger on `SubmitTicket` or explicit `EndEpochForFleet` |
| **Epoch Cleanup & Gas** | Deletes nested maps inside `endEpoch()` | Epoch-scoped buckets (never deleted): ~7.08M gas (v111) -> ~6.86M (v112) -> ~2.32M (v114) for 100 relays* |

*\*Benchmark numbers from [`test/DiodeRegistryLight_gas_test.sol`](../test/DiodeRegistryLight_gas_test.sol) (`scenarioB count=100`).*

---

## 9. Contract Review Notes, Edge Cases & Caveats

1. **`unchecked` Arithmetic Overflow Regression in `DiodeRegistryLight` (Fixed in Working Tree)**
   - In commit `83efa06` (v111), `EndEpochForFleet` used `Math.mulDiv(reward, node.score, fleet.score)` to prevent overflow on large client-signed `totalBytes`/`totalConnections`.
   - In commit `072b603` (v112–v114 deployed on Base/Moonbeam), the gas optimization replaced `Math.mulDiv` with `unchecked { uint256 value = (reward * nodeScore) / fleetScore; }` and wrapped score accumulation in `unchecked`.
   - **Impact on v114 (fixed in Base v115)**: A single allowlisted client signing an artificially huge `totalBytes` (e.g., `type(uint256).max / 10_000` with an 18-decimal fleet balance) causes `reward * nodeScore` to **silently wrap modulo $2^{256}$**, underpaying the relay and leaking the difference to `foundationWithdrawableBalance`. Previously `testReward_Overflow_Fix` only checked that `EndEpochForAllFleets()` did not revert.
   - **Fix applied in `contracts/DiodeRegistryLight.sol`**: Restored `Math.mulDiv(reward, nodeScore, fleetScore)` in `EndEpochForFleet` (keeping only `unchecked { ++n; }`), removed `unchecked` around score accumulation in `updateTrafficCount`, and updated `testReward_Overflow_Fix` to assert exact `RelayRewards` and `foundationWithdrawableBalance` values. *(Deployed proxies require upgrading to pick up this fix.)*

2. **Fresh Fleet `fleet.currentEpoch == 0` Immediate Unstake**
   - `ContractStake` (`contracts/DiodeRegistryLight.sol:154-166`) does **not** initialize `fleet.currentEpoch = currentEpoch`.
   - Because `0 < currentEpoch` for any live Unix timestamp, an accountant can call `ContractStake`, `ContractUnstake`, and `EndEpochForFleet` back-to-back in the **same epoch**, immediately unlocking funds with zero epoch wait.

3. **`ContractUnstake` Overwrites `withdrawRequestSize`**
   - Calling `ContractUnstake(fleet, amount)` (`contracts/DiodeRegistryLight.sol:168-173`) replaces `fleet.withdrawRequestSize` rather than adding to it. Two sequential requests for `100` and `50` result in a withdrawal request of `50`. Passing `0` cancels a pending unstake.

4. **Strict 1-Epoch Submission Window**
   - `SubmitTicket` requires `epoch + 1 == currentEpoch` (`contracts/DiodeRegistryLight.sol:339`). Tickets collected during epoch `E` cannot be submitted early (during `E`) and expire permanently the moment epoch `E+2` begins.

5. **Epoch Rollover Gas Spike on First `SubmitTicket`**
   - The first node to call `SubmitTicket` for a fleet after an epoch boundary pays the gas for `doEndEpoch()` and `EndEpochForFleet(fleet)` (~2.32M gas at 100 active relays per `V114_SCENARIO_B_100` in [`test/DiodeRegistryLight_gas_test.sol`](../test/DiodeRegistryLight_gas_test.sol)). Note the stale comment on line 19 of that test file still mentions `~4_543_999` from before commit `97502b8`.
   - Keepers or operators can absorb this cost explicitly by calling `EndEpoch()` and `EndEpochForFleet(fleet)` right after an epoch boundary.

6. **`DevFleetContract` + `ecrecover == address(0)`**
   - `SubmitTicket` does not explicitly check `client != address(0)`. On `DevFleetContract`, `DeviceAllowlist(address(0))` returns `true` unconditionally, so a malformed signature where `ecrecover` returns `address(0)` will be accepted as valid client `0x000...000`.

7. **Decoupled `DiodeNodeRegistry` and `DiodeRegistryLight`**
   - Nodes staking in `DiodeNodeRegistry` do not gain any on-chain enforcement in `DiodeRegistryLight`.
   - `RelayWithdraw(nodeAddress)` always pays `nodeAddress` directly rather than the `accountant` stored in `DiodeNodeRegistry`.

8. **Storage & Enumeration Caveats**
   - **`FleetContractUpgradeable` v400**: `_allowlistSet` (`contracts/FleetContractUpgradeable.sol:36-41`) only tracks entries added or modified *after* the upgrade to v400; pre-existing allowlisted devices remain valid in `DeviceAllowlist()` but are omitted from `GetDeviceCount()` / `GetDeviceList()` until set again.
   - **`DiodeRegistryLight.relayArray`**: Under v113+/v114 lazy registration (`contracts/DiodeRegistryLight.sol:187-196`), a relay node only appears in `relayArray` after its **first `RelayWithdraw`**, not when it first earns rewards.
   - **`FleetContractUpgradeable.transferOperator`**: Updating `operator` via `transferOperator` (`contracts/FleetContractUpgradeable.sol:110-114`) simultaneously overwrites `accountant` with the same address.

9. **Client Address Sharing & `localAddress`**
   - `localAddress` is included in the signed ticket hash but excluded from the deduplication key `(fleet, submissionEpoch, node, client)`. Multiple devices sharing the same keypair against the same fleet and relay compete on a single monotonic `client.score`, so only the highest value counts.
