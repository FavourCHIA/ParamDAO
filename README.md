# ParamDAO — On-Chain Governance Parameter Registry

ParamDAO is a decentralized governance system built in Clarity for the Stacks blockchain. It replaces hardcoded protocol constants with a live, on-chain registry of named parameters that can only be changed through a community voting process. Any change to a governed parameter must pass through a formal proposal, survive a token-weighted vote, wait through a timelock period, and then be explicitly enacted. This creates a fully auditable, manipulation-resistant pipeline for protocol evolution.

---

## Why Govern Parameters On-Chain?

Protocols that store configuration values as contract constants must redeploy to change them. Protocols that let an admin change values unilaterally expose users to rug risk. ParamDAO solves both problems by giving the community control over protocol parameters through a transparent governance process while keeping the values live and readable on-chain at all times.

Examples of parameters suited for ParamDAO governance:

- `protocol.fee.bps` — fee rate charged on trades or settlements
- `staking.min-amount` — minimum lockup for staking participation
- `rewards.emission-rate` — token emission per block
- `liquidation.threshold` — collateral ratio triggering liquidation
- `withdraw.cooldown-blocks` — delay between withdrawal request and execution

---

## Governance Flow
```
1. Council registers parameter with bounds and initial value
2. Token holder submits proposal with new value and rationale
   └── 12-block pending period before voting opens
3. Voting window opens (1008 blocks / ~7 days)
   └── Holders cast "yes", "no", or "abstain" weighted by power
4. Voting window closes
   └── Timelock begins (288 blocks / ~2 days)
5. After timelock, anyone calls enact-proposal()
   └── Parameter updated on-chain if quorum and approval met
```

### Success Criteria

A proposal succeeds and becomes enactable only if:
- Total votes cast (yes + no) ≥ 1,000,000 units (quorum)
- Yes votes ≥ 60% of (yes + no) votes — abstains are excluded from this ratio

Abstain votes count toward quorum but not toward the approval ratio. This encourages participation from undecided stakeholders who want to signal engagement without influencing the outcome.

---

## Features

### Named Parameter Registry
Parameters are stored as `(string-ascii 64)` keys with a current value, minimum and maximum bounds, update count, description, and locked flag. Any part of the system can query `read-param` to get the current live value.

### Proposer Stake Gating
Only addresses with voting power greater than zero can submit proposals. This prevents spam proposals from addresses with no governance stake.

### Execution Timelock
A 2-day timelock (288 blocks) between the end of voting and the earliest execution block prevents flash governance attacks — scenarios where an attacker acquires voting power, passes a proposal, and executes it within a single block range.

### Parameter Locking
The council can permanently lock any parameter using `lock-param`. Locked parameters cannot be changed by any future proposal, making them effectively immutable constants. This is useful for parameters that should be governance-controlled during early protocol development but locked permanently after stabilization.

### Abstain Voting
The three-option vote (yes / no / abstain) gives stakeholders a way to signal engagement with a proposal without committing to either side. Abstain votes are counted separately and excluded from the approval ratio calculation.

### Proposal Cancellation
The proposer or council can cancel any active proposal before the voting window ends. Once the voting window closes, a proposal can no longer be cancelled — it can only succeed or fail based on the vote outcome.

---

## Getting Started

### Deploy
```bash
clarinet new param-dao
cd param-dao
clarinet check
clarinet deploy --network testnet
```

### Register a Parameter (Council)
```clarity
(contract-call? .governance register-param
  "protocol.fee.bps"
  u50
  u0
  u1000
  "Fee charged on all protocol settlements, expressed in basis points"
)
```

### Assign Voting Power (Council)
```clarity
(contract-call? .governance set-voting-power
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ
  u10000
)
```

### Propose a Change
```clarity
(contract-call? .governance propose-change
  "protocol.fee.bps"
  u25
  "Reducing fee from 0.5% to 0.25% to improve competitiveness with other AMMs"
)
```

### Vote
```clarity
(contract-call? .governance cast-vote u1 "yes")
```

### Enact After Timelock
```clarity
(contract-call? .governance enact-proposal u1)
```

### Read a Parameter Live Value
```clarity
(contract-call? .governance read-param "protocol.fee.bps")
```

---

## Function Reference

### Council Functions

| Function | Parameters | Description |
|----------|-----------|-------------|
| `register-param` | `key, initial-value, min-value, max-value, description` | Add a new governable parameter |
| `set-voting-power` | `holder principal, power uint` | Assign governance weight to an address |
| `set-guardian` | `new-guardian (optional principal)` | Assign emergency guardian |
| `lock-param` | `param-key string-ascii 64` | Permanently freeze a parameter against change |
| `transfer-council` | `new-council principal` | Transfer council key |

### Governance Functions

| Function | Parameters | Description |
|----------|-----------|-------------|
| `propose-change` | `param-key, proposed-value, rationale` | Submit a parameter change proposal |
| `cast-vote` | `proposal-id uint, stance string-ascii 8` | Vote yes, no, or abstain |
| `enact-proposal` | `proposal-id uint` | Execute an approved, timelocked proposal |
| `cancel-proposal` | `proposal-id uint` | Cancel before voting window ends |

### Read-Only Functions

| Function | Parameters | Description |
|----------|-----------|-------------|
| `read-param` | `param-key string-ascii 64` | Current value, bounds, and update history |
| `get-proposal` | `proposal-id uint` | Full proposal state |
| `get-voter-record` | `proposal-id uint, voter principal` | How and when an address voted |
| `get-proposal-outcome` | `proposal-id uint` | Vote totals, approval %, quorum and approval status |
| `get-voting-power-of` | `holder principal` | Address's current governance weight |
| `get-total-voting-power` | — | System-wide voting supply |

---

## Error Codes

| Code | Constant | Trigger Condition |
|------|----------|--------------------|
| u500 | ERR_ACCESS_DENIED | Caller is not council, or has zero voting power |
| u501 | ERR_PARAM_MISSING | Parameter key not found in registry |
| u502 | ERR_PARAM_EXISTS | Parameter already registered, or is locked |
| u503 | ERR_PROPOSAL_MISSING | Proposal ID does not exist |
| u504 | ERR_VOTE_PERIOD_ACTIVE | Action requires voting to be over |
| u505 | ERR_VOTE_PERIOD_ENDED | Voting window has already closed |
| u506 | ERR_ALREADY_VOTED | This address already voted on this proposal |
| u507 | ERR_PROPOSAL_ENACTED | Proposal has already been executed or cancelled |
| u508 | ERR_VALUE_OUT_OF_RANGE | Proposed value is outside the registered min/max bounds |
| u509 | ERR_QUORUM_NOT_MET | Total votes cast did not reach the quorum threshold |
| u510 | ERR_PROPOSAL_DEFEATED | Yes votes did not reach 60% of yes + no votes |
| u511 | ERR_TIMELOCK_ACTIVE | Execution attempted before timelock period has elapsed |
| u512 | ERR_EMPTY_KEY | Parameter key string was empty |

---

## Security Considerations

- The 12-block pending delay between proposal submission and voting start prevents same-block manipulation
- The 2-day timelock between vote end and execution prevents flash governance attacks
- Voting power is set externally by the council — in production this should be driven by a token contract that updates power on every transfer
- Snapshot supply is captured at proposal creation to prevent power manipulation after submission
- Locked parameters are permanently immutable — the lock cannot be reversed
