# ValidatorVote

A decentralized stake-weighted voting system for blockchain validator selection and rotation, built on the Stacks blockchain using Clarity smart contracts. The system implements commitment bonding, stake-weighted governance, and slashing-based reputation mechanics for secure validator management.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage](#usage)
- [Contract Functions](#contract-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)
- [License](#license)

## Overview

ValidatorVote provides a trustless mechanism for selecting and managing blockchain validators through economic incentives. Validators stake STX tokens to participate in the network, vote for other validators, and can be slashed for misbehavior through community governance.

The system uses epochs to organize voting periods and validator rotation, with reputation scores that reward consistent participation and penalize malicious behavior.

## Features

### Validator Registration and Staking
- Register as a validator with customizable commitment periods
- Stake STX tokens to increase voting weight
- Commitment bonding prevents immediate withdrawal of stakes

### Stake-Weighted Voting
- Voting power calculated from stake amount and reputation score
- One vote per epoch per validator
- Transparent vote tallying per epoch

### Reputation System
- Initial reputation score of 100 for new validators
- Maximum reputation cap of 1000
- Reputation influences voting power alongside stake
- Admin-controlled participation rewards

### Slashing Mechanism
- Community-driven slash proposals for misbehavior
- Stake-weighted voting on slash proposals
- 10% stake penalty and 50% reputation penalty on successful slash
- Protection against self-slashing

### Epoch-Based Governance
- Configurable epoch length (default: ~1 day / 144 blocks)
- Epoch advancement callable by any participant
- Historical vote tallies preserved per epoch

### Unstaking with Cooldown
- Request-based unstaking process
- 72-block cooldown period (~12 hours)
- Prevents rapid stake manipulation

## Technical Specifications

| Parameter | Value | Description |
|-----------|-------|-------------|
| Blockchain | Stacks | Layer 2 Bitcoin blockchain |
| Language | Clarity | Decidable smart contract language |
| Minimum Stake | 1,000,000 micro-STX | 1 STX minimum to participate |
| Maximum Validators | 100 | Upper limit on registered validators |
| Epoch Length | 144 blocks | Approximately 1 day |
| Slash Percentage | 10% | Stake penalty on successful slash |
| Cooldown Period | 72 blocks | ~12 hours for unstaking |
| Initial Reputation | 100 | Starting reputation for new validators |
| Maximum Reputation | 1000 | Cap on reputation score |
| Default Active Set | 21 | Number of active validators per epoch |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR_NOT_AUTHORIZED | Caller lacks required permissions |
| u101 | ERR_ALREADY_REGISTERED | Validator already registered |
| u102 | ERR_NOT_REGISTERED | Caller is not a registered validator |
| u103 | ERR_INSUFFICIENT_STAKE | Stake below minimum requirement |
| u104 | ERR_INVALID_AMOUNT | Invalid amount specified |
| u105 | ERR_VALIDATOR_NOT_FOUND | Validator does not exist |
| u106 | ERR_ALREADY_VOTED | Already voted in this context |
| u107 | ERR_VOTING_CLOSED | Voting is not currently active |
| u108 | ERR_INVALID_EPOCH | Invalid epoch specified |
| u109 | ERR_CANNOT_SLASH_SELF | Cannot propose slash against self |
| u110 | ERR_INSUFFICIENT_REPUTATION | Reputation below required threshold |
| u111 | ERR_COOLDOWN_ACTIVE | Cooldown period still active |
| u112 | ERR_NO_STAKE_TO_WITHDRAW | No pending unstake request |
| u113 | ERR_TRANSFER_FAILED | STX transfer failed |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v1.0.0 or higher
- [Node.js](https://nodejs.org/) v16 or higher (for testing)
- [Stacks Wallet](https://www.hiro.so/wallet) (for deployment)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-org/ValidatorVote.git
cd ValidatorVote
```

2. Install dependencies:
```bash
cd ValidatorVote_contract
npm install
```

3. Verify the setup:
```bash
clarinet check
```

4. Run tests:
```bash
clarinet test
```

Or using Vitest:
```bash
npm test
```

## Usage

### Registering as a Validator

```clarity
;; Register with a 1000-block commitment period
(contract-call? .ValidatorVote register-validator u1000)
```

### Staking STX

```clarity
;; Stake 10 STX (10,000,000 micro-STX)
(contract-call? .ValidatorVote stake u10000000)
```

### Voting for a Validator

```clarity
;; Vote for a validator in the current epoch
(contract-call? .ValidatorVote vote-for-validator 'ST1VALIDATOR_ADDRESS)
```

### Requesting Unstake

```clarity
;; Request to unstake 5 STX
(contract-call? .ValidatorVote request-unstake u5000000)

;; After cooldown period, complete the unstake
(contract-call? .ValidatorVote complete-unstake)
```

### Proposing a Slash

```clarity
;; Propose slashing a misbehaving validator
;; reason-hash is a 32-byte hash of the evidence/reason
(contract-call? .ValidatorVote propose-slash
    'ST1TARGET_ADDRESS
    0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef)
```

### Voting on Slash Proposal

```clarity
;; Vote in favor of the slash
(contract-call? .ValidatorVote vote-on-slash
    'ST1PROPOSER_ADDRESS
    'ST1TARGET_ADDRESS
    true)
```

### Reading Contract State

```clarity
;; Get validator information
(contract-call? .ValidatorVote get-validator-info 'ST1VALIDATOR_ADDRESS)

;; Get current epoch
(contract-call? .ValidatorVote get-current-epoch)

;; Get voting power
(contract-call? .ValidatorVote get-voting-power 'ST1VALIDATOR_ADDRESS)

;; Check if address has voted
(contract-call? .ValidatorVote has-voted 'ST1VOTER_ADDRESS)
```

## Contract Functions

### Public Functions

#### Validator Management

| Function | Parameters | Description |
|----------|------------|-------------|
| `register-validator` | `commitment-blocks: uint` | Register as a validator with a commitment period |
| `stake` | `amount: uint` | Stake STX tokens to increase voting weight |
| `request-unstake` | `amount: uint` | Initiate unstaking process (starts cooldown) |
| `complete-unstake` | none | Complete unstake after cooldown period |

#### Voting

| Function | Parameters | Description |
|----------|------------|-------------|
| `vote-for-validator` | `validator: principal` | Cast a vote for a validator in current epoch |
| `advance-epoch` | none | Advance to the next epoch (callable by anyone) |

#### Slashing

| Function | Parameters | Description |
|----------|------------|-------------|
| `propose-slash` | `target: principal, reason-hash: (buff 32)` | Propose slashing a validator |
| `vote-on-slash` | `proposer: principal, target: principal, vote-for: bool` | Vote on a slash proposal |
| `execute-slash` | `proposer: principal, target: principal, slash-epoch: uint` | Execute a passed slash proposal |

#### Admin Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `set-voting-active` | `active: bool` | Enable or disable voting |
| `set-active-set-size` | `size: uint` | Set the active validator set size |
| `reward-participation` | `validator: principal, bonus: uint` | Award reputation bonus to a validator |

### Read-Only Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `get-validator-info` | `validator: principal` | `optional tuple` | Get validator details |
| `get-current-epoch` | none | `uint` | Get current epoch number |
| `get-total-staked` | none | `uint` | Get total STX staked |
| `get-validator-count` | none | `uint` | Get number of registered validators |
| `get-voting-power` | `validator: principal` | `response uint` | Calculate voting power |
| `get-vote-tally` | `validator: principal, epoch: uint` | `uint` | Get votes for validator in epoch |
| `has-voted` | `voter: principal` | `bool` | Check if voted in current epoch |
| `get-pending-unstake` | `account: principal` | `optional tuple` | Get pending unstake details |
| `get-slash-proposal` | `proposer, target, epoch` | `optional tuple` | Get slash proposal details |
| `is-voting-active` | none | `bool` | Check if voting is enabled |
| `get-active-set-size` | none | `uint` | Get active validator set size |
| `get-min-stake` | none | `uint` | Get minimum stake requirement |
| `is-active-validator` | `validator: principal` | `bool` | Check if validator is active |

## Deployment Guide

### Local Development (Devnet)

1. Start a local Devnet:
```bash
cd ValidatorVote_contract
clarinet devnet start
```

2. Deploy contracts in Clarinet console:
```bash
clarinet console
```

### Testnet Deployment

1. Configure your deployment wallet in `settings/Devnet.toml` or create a testnet configuration.

2. Deploy using Clarinet:
```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. Verify deployment on the [Stacks Explorer](https://explorer.stacks.co/?chain=testnet).

### Mainnet Deployment

1. Create a mainnet deployment plan:
```bash
clarinet deployments generate --mainnet
```

2. Review the deployment plan carefully.

3. Apply deployment (requires STX for transaction fees):
```bash
clarinet deployments apply --mainnet
```

4. Verify on [Stacks Explorer](https://explorer.stacks.co/).

### Post-Deployment Setup

1. The deployer address becomes the CONTRACT_OWNER with admin privileges.
2. Configure the active validator set size if different from default (21).
3. Voting is enabled by default upon deployment.

## Security Notes

### Access Control
- Admin functions (`set-voting-active`, `set-active-set-size`, `reward-participation`) are restricted to the contract owner (deployer).
- The contract owner is set at deployment time and cannot be changed.

### Stake Safety
- STX transfers use the built-in `stx-transfer?` function with proper error handling.
- Cooldown periods prevent flash-loan style attacks on voting.
- Commitment periods prevent immediate stake withdrawal after registration.

### Voting Integrity
- Each validator can only vote once per epoch.
- Voting power is calculated at vote time, preventing manipulation.
- Historical votes and tallies are preserved and queryable.

### Slashing Protections
- Validators cannot slash themselves.
- Slash proposals require community consensus (majority vote).
- Slash execution is permanent and cannot be reversed.
- Both stake and reputation are penalized on successful slash.

### Known Considerations
- The contract owner has significant privileges; consider a multisig or DAO for production.
- Epoch advancement is permissionless; anyone can call `advance-epoch`.
- Slashed funds are effectively burned (remain in contract), not redistributed.
- Reputation decay is defined but requires external calls to apply.

### Audit Recommendations
- Conduct a professional security audit before mainnet deployment.
- Test thoroughly on testnet with realistic scenarios.
- Monitor validator behavior and slash proposal activity.
- Consider implementing time-locks for admin functions.

## Project Structure

```
ValidatorVote/
├── README.md
├── ValidatorVote_contract/
│   ├── Clarinet.toml
│   ├── contracts/
│   │   └── ValidatorVote.clar
│   ├── tests/
│   ├── settings/
│   ├── package.json
│   ├── tsconfig.json
│   └── vitest.config.js
└── .gitignore
```

## License

This project is open source. See the LICENSE file for details.

---

For questions, issues, or contributions, please open an issue or pull request on the project repository.
