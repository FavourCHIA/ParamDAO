;; ParamDAO: On-Chain Governance Parameter Registry

;; Errors
(define-constant ERR_ACCESS_DENIED (err u500))
(define-constant ERR_PARAM_MISSING (err u501))
(define-constant ERR_PARAM_EXISTS (err u502))
(define-constant ERR_PROPOSAL_MISSING (err u503))
(define-constant ERR_VOTE_PERIOD_ACTIVE (err u504))
(define-constant ERR_VOTE_PERIOD_ENDED (err u505))
(define-constant ERR_ALREADY_VOTED (err u506))
(define-constant ERR_PROPOSAL_ENACTED (err u507))
(define-constant ERR_VALUE_OUT_OF_RANGE (err u508))
(define-constant ERR_QUORUM_NOT_MET (err u509))
(define-constant ERR_PROPOSAL_DEFEATED (err u510))
(define-constant ERR_TIMELOCK_ACTIVE (err u511))
(define-constant ERR_EMPTY_KEY (err u512))

;; Governance Config
(define-constant INITIAL_QUORUM_THRESHOLD u1000000)
(define-constant INITIAL_APPROVAL_PCT u60)
(define-constant VOTE_DURATION_BLOCKS u1008)
(define-constant TIMELOCK_BLOCKS u288)
(define-constant MAX_PARAM_VALUE u1000000000)
(define-constant GUARDIAN_DELAY u144)

;; State
(define-data-var council principal tx-sender)
(define-data-var guardian (optional principal) none)
(define-data-var proposal-nonce uint u0)
(define-data-var total-voting-power uint u0)

(define-map param-registry
  { param-key: (string-ascii 64) }
  {
    current-value: uint,
    min-value: uint,
    max-value: uint,
    last-updated: uint,
    update-count: uint,
    description: (string-ascii 256),
    locked: bool
  }
)

(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    param-key: (string-ascii 64),
    proposed-value: uint,
    rationale: (string-ascii 256),
    vote-start: uint,
    vote-end: uint,
    execution-after: uint,
    yes-votes: uint,
    no-votes: uint,
    abstain-votes: uint,
    enacted: bool,
    cancelled: bool,
    snapshot-supply: uint
  }
)

(define-map voter-records
  { proposal-id: uint, voter: principal }
  {
    stance: (string-ascii 8),
    weight: uint,
    recorded-at: uint
  }
)

(define-map voting-power
  { holder: principal }
  { power: uint }
)

;; Private Helpers

(define-private (is-council)
  (is-eq tx-sender (var-get council))
)

(define-private (is-guardian)
  (match (var-get guardian)
    g (is-eq tx-sender g)
    false
  )
)

(define-private (get-power (addr principal))
  (default-to u0 (get power (map-get? voting-power { holder: addr })))
)

(define-private (proposal-is-votable (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    p (and
        (>= block-height (get vote-start p))
        (<= block-height (get vote-end p))
        (not (get enacted p))
        (not (get cancelled p))
      )
    false
  )
)

(define-private (validate-param-value (param-key (string-ascii 64)) (value uint))
  (match (map-get? param-registry { param-key: param-key })
    param (and
      (>= value (get min-value param))
      (<= value (get max-value param))
    )
    false
  )
)

;; Council Functions

(define-public (register-param
    (param-key (string-ascii 64))
    (initial-value uint)
    (min-value uint)
    (max-value uint)
    (description (string-ascii 256)))
  (begin
    (asserts! (is-council) ERR_ACCESS_DENIED)
    (asserts! (> (len param-key) u0) ERR_EMPTY_KEY)
    (asserts! (is-none (map-get? param-registry { param-key: param-key })) ERR_PARAM_EXISTS)
    (asserts! (<= min-value initial-value) ERR_VALUE_OUT_OF_RANGE)
    (asserts! (>= max-value initial-value) ERR_VALUE_OUT_OF_RANGE)
    (asserts! (<= max-value MAX_PARAM_VALUE) ERR_VALUE_OUT_OF_RANGE)
    (map-set param-registry
      { param-key: param-key }
      {
        current-value: initial-value,
        min-value: min-value,
        max-value: max-value,
        last-updated: block-height,
        update-count: u0,
        description: description,
        locked: false
      }
    )
    (ok true)
  )
)

(define-public (set-voting-power (holder principal) (power uint))
  (begin
    (asserts! (is-council) ERR_ACCESS_DENIED)
    (let ((old-power (get-power holder)))
      (var-set total-voting-power (+ (- (var-get total-voting-power) old-power) power))
      (map-set voting-power { holder: holder } { power: power })
    )
    (ok true)
  )
)

(define-public (set-guardian (new-guardian (optional principal)))
  (begin
    (asserts! (is-council) ERR_ACCESS_DENIED)
    (var-set guardian new-guardian)
    (ok true)
  )
)

(define-public (lock-param (param-key (string-ascii 64)))
  (let ((param (unwrap! (map-get? param-registry { param-key: param-key }) ERR_PARAM_MISSING)))
    (asserts! (is-council) ERR_ACCESS_DENIED)
    (map-set param-registry { param-key: param-key } (merge param { locked: true }))
    (ok true)
  )
)

(define-public (transfer-council (new-council principal))
  (begin
    (asserts! (is-council) ERR_ACCESS_DENIED)
    (var-set council new-council)
    (ok true)
  )
)

;; Proposal Functions

(define-public (propose-change
    (param-key (string-ascii 64))
    (proposed-value uint)
    (rationale (string-ascii 256)))
  (let (
    (param (unwrap! (map-get? param-registry { param-key: param-key }) ERR_PARAM_MISSING))
    (proposer-power (get-power tx-sender))
    (proposal-id (+ (var-get proposal-nonce) u1))
    (vote-start (+ block-height u12))
    (vote-end (+ vote-start VOTE_DURATION_BLOCKS))
  )
    (asserts! (> proposer-power u0) ERR_ACCESS_DENIED)
    (asserts! (not (get locked param)) ERR_PARAM_EXISTS)
    (asserts! (validate-param-value param-key proposed-value) ERR_VALUE_OUT_OF_RANGE)
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer: tx-sender,
        param-key: param-key,
        proposed-value: proposed-value,
        rationale: rationale,
        vote-start: vote-start,
        vote-end: vote-end,
        execution-after: (+ vote-end TIMELOCK_BLOCKS),
        yes-votes: u0,
        no-votes: u0,
        abstain-votes: u0,
        enacted: false,
        cancelled: false,
        snapshot-supply: (var-get total-voting-power)
      }
    )
    (var-set proposal-nonce proposal-id)
    (ok proposal-id)
  )
)

(define-public (cast-vote (proposal-id uint) (stance (string-ascii 8)))
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_MISSING))
    (voter-power (get-power tx-sender))
  )
    (asserts! (proposal-is-votable proposal-id) ERR_VOTE_PERIOD_ENDED)
    (asserts! (> voter-power u0) ERR_ACCESS_DENIED)
    (asserts! (is-none (map-get? voter-records { proposal-id: proposal-id, voter: tx-sender })) ERR_ALREADY_VOTED)
    (asserts! (or (is-eq stance "yes") (is-eq stance "no") (is-eq stance "abstain")) ERR_VALUE_OUT_OF_RANGE)
    (map-set voter-records
      { proposal-id: proposal-id, voter: tx-sender }
      { stance: stance, weight: voter-power, recorded-at: block-height }
    )
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal {
        yes-votes: (if (is-eq stance "yes") (+ (get yes-votes proposal) voter-power) (get yes-votes proposal)),
        no-votes: (if (is-eq stance "no") (+ (get no-votes proposal) voter-power) (get no-votes proposal)),
        abstain-votes: (if (is-eq stance "abstain") (+ (get abstain-votes proposal) voter-power) (get abstain-votes proposal))
      })
    )
    (ok true)
  )
)

(define-public (enact-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_MISSING))
    (param (unwrap! (map-get? param-registry { param-key: (get param-key proposal) }) ERR_PARAM_MISSING))
    (total-cast (+ (get yes-votes proposal) (get no-votes proposal)))
    (approval-pct (if (> total-cast u0) (/ (* (get yes-votes proposal) u100) total-cast) u0))
  )
    (asserts! (not (get enacted proposal)) ERR_PROPOSAL_ENACTED)
    (asserts! (not (get cancelled proposal)) ERR_PROPOSAL_ENACTED)
    (asserts! (> block-height (get vote-end proposal)) ERR_VOTE_PERIOD_ACTIVE)
    (asserts! (>= block-height (get execution-after proposal)) ERR_TIMELOCK_ACTIVE)
    (asserts! (>= total-cast INITIAL_QUORUM_THRESHOLD) ERR_QUORUM_NOT_MET)
    (asserts! (>= approval-pct INITIAL_APPROVAL_PCT) ERR_PROPOSAL_DEFEATED)
    (map-set param-registry
      { param-key: (get param-key proposal) }
      (merge param {
        current-value: (get proposed-value proposal),
        last-updated: block-height,
        update-count: (+ (get update-count param) u1)
      })
    )
    (map-set proposals { proposal-id: proposal-id } (merge proposal { enacted: true }))
    (ok true)
  )
)

(define-public (cancel-proposal (proposal-id uint))
  (let ((proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_MISSING)))
    (asserts! (or (is-council) (is-eq tx-sender (get proposer proposal))) ERR_ACCESS_DENIED)
    (asserts! (not (get enacted proposal)) ERR_PROPOSAL_ENACTED)
    (asserts! (<= block-height (get vote-end proposal)) ERR_VOTE_PERIOD_ENDED)
    (map-set proposals { proposal-id: proposal-id } (merge proposal { cancelled: true }))
    (ok true)
  )
)

;; Read-Only Functions

(define-read-only (read-param (param-key (string-ascii 64)))
  (map-get? param-registry { param-key: param-key })
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-voter-record (proposal-id uint) (voter principal))
  (map-get? voter-records { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-voting-power-of (holder principal))
  (get-power holder)
)

(define-read-only (get-proposal-outcome (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (let (
        (total-cast (+ (get yes-votes proposal) (get no-votes proposal)))
        (approval-pct (if (> total-cast u0) (/ (* (get yes-votes proposal) u100) total-cast) u0))
      )
        (ok {
          yes-votes: (get yes-votes proposal),
          no-votes: (get no-votes proposal),
          abstain-votes: (get abstain-votes proposal),
          total-cast: total-cast,
          approval-pct: approval-pct,
          quorum-met: (>= total-cast INITIAL_QUORUM_THRESHOLD),
          approved: (>= approval-pct INITIAL_APPROVAL_PCT),
          enacted: (get enacted proposal),
          cancelled: (get cancelled proposal)
        })
      )
    ERR_PROPOSAL_MISSING
  )
)

(define-read-only (get-total-voting-power)
  (var-get total-voting-power)
)