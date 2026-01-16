# DevPermit

Transparent development voting platform for land-use authorization and construction permit approvals with oracle-verified compliance and multi-stage approval workflows.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Architecture](#architecture)
- [Installation](#installation)
- [Usage](#usage)
- [Contract Functions](#contract-functions)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)
- [License](#license)

## Overview

DevPermit is a decentralized smart contract system built on the Stacks blockchain that enables transparent, auditable permit approval processes for construction and land-use applications. The platform implements a multi-stage workflow with oracle-verified compliance checks, ensuring that all permit decisions are recorded immutably on-chain while maintaining accountability through authorized reviewer voting.

The system addresses common challenges in traditional permit approval processes:

- Lack of transparency in decision-making
- Difficulty in tracking permit status and history
- No verifiable compliance verification
- Limited public participation in the approval process

## Features

### Multi-Stage Approval Workflow

The contract implements a comprehensive seven-stage approval process:

1. **Submission** - Applicant submits permit application with project details
2. **Initial Review** - Authorized reviewers perform preliminary assessment
3. **Public Comment** - Community members can submit comments (144 block period, approximately 1 day)
4. **Compliance Check** - Oracle-verified regulatory compliance verification
5. **Final Vote** - Authorized reviewers cast approval/rejection votes
6. **Approved** - Permit granted (60% approval threshold met)
7. **Rejected** - Permit denied (threshold not met or cancelled)

### Oracle-Verified Compliance

External compliance oracles can submit verification results including:

- Boolean compliance status
- Numerical compliance score (0-100)
- Immutable on-chain record of verification

### Permit Type Support

Four categories of development permits:

- Residential (Type 1)
- Commercial (Type 2)
- Industrial (Type 3)
- Mixed Use (Type 4)

### Transparent Voting System

- Only authorized reviewers can vote on permits
- 60% approval threshold required for permit approval
- Minimum 3 votes required before finalization
- All votes recorded immutably with block height timestamps
- Prevents duplicate voting per permit

### Public Comment System

- Any address can submit comments during the public comment period
- Comments stored as hashes for gas efficiency (full content stored off-chain)
- Support/opposition sentiment tracking
- Comment count tracking per permit

### Complete Audit Trail

- Stage transition history with timestamps
- Reviewer activity tracking
- Vote records with block heights
- Immutable permit lifecycle documentation

## Technical Specifications

| Specification | Value |
|---------------|-------|
| Blockchain | Stacks |
| Language | Clarity 3 |
| Epoch | Latest |
| Approval Threshold | 60% |
| Minimum Votes | 3 |
| Public Comment Period | 144 blocks (~1 day) |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller lacks required permissions |
| u101 | ERR-INVALID-PERMIT | Permit ID does not exist |
| u102 | ERR-INVALID-STAGE | Operation not valid for current stage |
| u103 | ERR-ALREADY-VOTED | Reviewer has already voted on this permit |
| u104 | ERR-VOTING-CLOSED | Voting period has ended |
| u105 | ERR-INVALID-STATUS | Invalid permit status or type |
| u106 | ERR-ORACLE-NOT-SET | No oracle address configured |
| u107 | ERR-COMPLIANCE-NOT-VERIFIED | Compliance verification required |
| u108 | ERR-INSUFFICIENT-VOTES | Minimum vote count not reached |
| u109 | ERR-PERMIT-EXISTS | Permit already exists |
| u110 | ERR-INVALID-REVIEWER | Reviewer not found or invalid |
| u111 | ERR-STAGE-NOT-COMPLETE | Current stage requirements not met |

## Architecture

### Data Structures

**Permits Map**
```
{
  applicant: principal,
  permit-type: uint,
  location-hash: (buff 32),
  description: (string-utf8 256),
  current-stage: uint,
  submission-block: uint,
  last-stage-change: uint,
  votes-for: uint,
  votes-against: uint,
  compliance-verified: bool,
  compliance-score: uint,
  is-active: bool
}
```

**Authorized Reviewers Map**
```
{
  is-active: bool,
  review-count: uint,
  added-block: uint
}
```

**Permit Votes Map**
```
{
  vote: bool,
  vote-block: uint,
  stage-voted: uint
}
```

**Permit Comments Map**
```
{
  commenter: principal,
  comment-hash: (buff 32),
  block-height: uint,
  is-support: bool
}
```

### Access Control

- **Admin**: Full contract control, can set oracle, manage reviewers, cancel permits
- **Reviewers**: Can advance stages, cast votes, finalize permits
- **Oracle**: Can submit compliance verification results
- **Public**: Can submit permits and add comments during public comment period

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0.0 or later)
- [Node.js](https://nodejs.org/) (v16 or later, optional for testing frameworks)

### Setup

1. Clone the repository:

```bash
git clone https://github.com/your-org/DevPermit.git
cd DevPermit
```

2. Navigate to the contract directory:

```bash
cd DevPermit_contract
```

3. Install dependencies and verify setup:

```bash
clarinet check
```

4. Run the test suite:

```bash
clarinet test
```

## Usage

### Submitting a Permit Application

```clarity
;; Submit a residential permit application
(contract-call? .DevPermit submit-permit
  u1                                    ;; permit-type: Residential
  0x1234...                             ;; location-hash: 32-byte hash of location data
  u"New single-family home construction" ;; description
)
;; Returns: (ok uint) - The new permit ID
```

### Adding a Public Comment

```clarity
;; Add a supporting comment during public comment stage
(contract-call? .DevPermit add-comment
  u1                    ;; permit-id
  0xabcd...             ;; comment-hash: 32-byte hash of comment content
  true                  ;; is-support: true for support, false for opposition
)
;; Returns: (ok uint) - The comment ID
```

### Casting a Vote (Reviewers Only)

```clarity
;; Vote to approve a permit
(contract-call? .DevPermit cast-vote
  u1      ;; permit-id
  true    ;; approve: true for approval, false for rejection
)
;; Returns: (ok bool)
```

### Advancing Permit Stage (Admin/Reviewers)

```clarity
;; Advance permit to the next stage
(contract-call? .DevPermit advance-stage u1)
;; Returns: (ok uint) - The new stage number
```

### Finalizing a Permit Decision

```clarity
;; Finalize permit after voting is complete
(contract-call? .DevPermit finalize-permit u1)
;; Returns: (ok uint) - Final stage (6 = Approved, 7 = Rejected)
```

### Querying Permit Information

```clarity
;; Get permit details
(contract-call? .DevPermit get-permit u1)

;; Get vote summary
(contract-call? .DevPermit get-permit-vote-summary u1)

;; Check if permit can be finalized
(contract-call? .DevPermit can-finalize-permit u1)

;; Get stage name
(contract-call? .DevPermit get-stage-name u3)
;; Returns: "Public Comment"
```

## Contract Functions

### Public Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `submit-permit` | `permit-type: uint, location-hash: (buff 32), description: (string-utf8 256)` | `(ok uint)` | Submit new permit application |
| `advance-stage` | `permit-id: uint` | `(ok uint)` | Advance permit to next stage |
| `cast-vote` | `permit-id: uint, approve: bool` | `(ok bool)` | Cast vote on permit (reviewers only) |
| `finalize-permit` | `permit-id: uint` | `(ok uint)` | Finalize permit decision |
| `add-comment` | `permit-id: uint, comment-hash: (buff 32), is-support: bool` | `(ok uint)` | Add public comment |
| `submit-compliance-verification` | `permit-id: uint, is-compliant: bool, score: uint` | `(ok bool)` | Oracle compliance submission |

### Admin Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `set-oracle` | `oracle-address: principal` | `(ok bool)` | Set compliance oracle address |
| `add-reviewer` | `reviewer: principal` | `(ok bool)` | Add authorized reviewer |
| `remove-reviewer` | `reviewer: principal` | `(ok bool)` | Remove authorized reviewer |
| `transfer-admin` | `new-admin: principal` | `(ok bool)` | Transfer admin rights |
| `cancel-permit` | `permit-id: uint` | `(ok bool)` | Cancel active permit |

### Read-Only Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `get-permit` | `permit-id: uint` | `(optional {...})` | Get permit details |
| `get-stage-name` | `stage: uint` | `string` | Get human-readable stage name |
| `get-permit-count` | none | `uint` | Get total permit count |
| `is-reviewer` | `address: principal` | `bool` | Check if address is reviewer |
| `get-reviewer-info` | `reviewer: principal` | `(optional {...})` | Get reviewer details |
| `get-vote` | `permit-id: uint, voter: principal` | `(optional {...})` | Get vote details |
| `get-comment` | `permit-id: uint, comment-id: uint` | `(optional {...})` | Get comment details |
| `get-comment-count` | `permit-id: uint` | `{count: uint}` | Get comment count |
| `get-stage-history` | `permit-id: uint, stage: uint` | `(optional {...})` | Get stage transition history |
| `get-oracle` | none | `(optional principal)` | Get oracle address |
| `get-admin` | none | `principal` | Get admin address |
| `get-permit-vote-summary` | `permit-id: uint` | `(ok {...})` | Get detailed vote summary |
| `can-finalize-permit` | `permit-id: uint` | `bool` | Check if permit can be finalized |
| `get-permit-type-name` | `permit-type: uint` | `string` | Get permit type name |

## Deployment

### Testnet Deployment

1. Configure your testnet wallet in Clarinet.toml

2. Deploy to testnet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply -p deployments/default.testnet-plan.yaml
```

### Mainnet Deployment

1. Configure mainnet settings in Clarinet.toml

2. Generate and review deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply deployment (requires STX for transaction fees):

```bash
clarinet deployments apply -p deployments/default.mainnet-plan.yaml
```

### Post-Deployment Configuration

After deployment, the admin should:

1. Set the compliance oracle address:
```clarity
(contract-call? .DevPermit set-oracle 'SP_ORACLE_ADDRESS)
```

2. Add authorized reviewers:
```clarity
(contract-call? .DevPermit add-reviewer 'SP_REVIEWER_1_ADDRESS)
(contract-call? .DevPermit add-reviewer 'SP_REVIEWER_2_ADDRESS)
(contract-call? .DevPermit add-reviewer 'SP_REVIEWER_3_ADDRESS)
```

## Security Considerations

### Access Control

- Admin operations are restricted to the contract deployer initially
- Reviewer status can only be modified by the admin
- Oracle functions are restricted to the designated oracle address
- Admin transfer should be performed carefully as it is irreversible

### Input Validation

- Permit types are validated against defined constants (1-4)
- Compliance scores must be within 0-100 range
- Stage transitions are validated to prevent skipping stages
- Duplicate votes are prevented through permit-votes mapping checks

### Timing Considerations

- Public comment period enforces minimum 144 block wait
- Stage transitions record block heights for audit purposes
- Vote timestamps are immutably recorded

### Oracle Security

- Oracle address should be a trusted, secure principal
- Consider using multi-sig or DAO-controlled oracle for production
- Compliance results are immutable once submitted

### Recommendations

1. **Reviewer Management**: Maintain at least 3 active reviewers to meet minimum vote requirements
2. **Oracle Reliability**: Implement oracle monitoring to ensure timely compliance submissions
3. **Admin Key Security**: Use hardware wallet or multi-sig for admin principal
4. **Off-Chain Data**: Store full comment content and location data securely off-chain with hash verification
5. **Upgrade Path**: Consider deploying behind a proxy pattern for future upgrades

### Known Limitations

- Comments store only hashes; full content requires off-chain storage
- No built-in mechanism for permit amendments after submission
- Reviewer removal does not invalidate previously cast votes
- No automatic stage expiration or timeout mechanisms

## License

This project is licensed under the MIT License. See the LICENSE file for details.

---

Built on the Stacks blockchain with Clarity smart contracts.
