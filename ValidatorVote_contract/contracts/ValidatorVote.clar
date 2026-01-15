;; title: ValidatorVote
;; version: 1.0.0
;; summary: Stake-weighted voting system for blockchain validator selection
;; description: A decentralized validator selection system using commitment bonding,
;;              stake-weighted voting, and slashing-based reputation mechanics.

;; ============================================
;; CONSTANTS
;; ============================================

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_ALREADY_REGISTERED (err u101))
(define-constant ERR_NOT_REGISTERED (err u102))
(define-constant ERR_INSUFFICIENT_STAKE (err u103))
(define-constant ERR_INVALID_AMOUNT (err u104))
(define-constant ERR_VALIDATOR_NOT_FOUND (err u105))
(define-constant ERR_ALREADY_VOTED (err u106))
(define-constant ERR_VOTING_CLOSED (err u107))
(define-constant ERR_INVALID_EPOCH (err u108))
(define-constant ERR_CANNOT_SLASH_SELF (err u109))
(define-constant ERR_INSUFFICIENT_REPUTATION (err u110))
(define-constant ERR_COOLDOWN_ACTIVE (err u111))
(define-constant ERR_NO_STAKE_TO_WITHDRAW (err u112))
(define-constant ERR_TRANSFER_FAILED (err u113))

;; System parameters
(define-constant MIN_STAKE u1000000) ;; Minimum stake: 1 STX (in micro-STX)
(define-constant MAX_VALIDATORS u100) ;; Maximum number of active validators
(define-constant EPOCH_LENGTH u144) ;; ~1 day in blocks (assuming 10 min blocks)
(define-constant SLASH_PERCENTAGE u10) ;; 10% slash penalty
(define-constant COOLDOWN_PERIOD u72) ;; ~12 hours cooldown for unstaking
(define-constant INITIAL_REPUTATION u100) ;; Starting reputation score
(define-constant MAX_REPUTATION u1000) ;; Maximum reputation score
(define-constant REPUTATION_DECAY u1) ;; Reputation decay per epoch if inactive

;; ============================================
;; DATA VARIABLES
;; ============================================

;; Current epoch number
(define-data-var current-epoch uint u0)

;; Total staked amount across all validators
(define-data-var total-staked uint u0)

;; Number of registered validators
(define-data-var validator-count uint u0)

;; Voting state
(define-data-var voting-active bool true)

;; Active validator set size for current epoch
(define-data-var active-set-size uint u21)

;; ============================================
;; DATA MAPS
;; ============================================

;; Validator registration and stake info
(define-map validators principal
    {
        stake: uint,
        reputation: uint,
        registered-at: uint,
        last-active-epoch: uint,
        is-active: bool,
        commitment-end-block: uint
    }
)

;; Pending unstake requests (for cooldown)
(define-map pending-unstakes principal
    {
        amount: uint,
        unlock-block: uint
    }
)

;; Vote records: (voter, epoch) -> voted-for-validator
(define-map votes {voter: principal, epoch: uint} principal)

;; Vote tallies per epoch: (validator, epoch) -> weighted votes received
(define-map vote-tallies {validator: principal, epoch: uint} uint)

;; Slash proposals
(define-map slash-proposals {proposer: principal, target: principal, epoch: uint}
    {
        votes-for: uint,
        votes-against: uint,
        executed: bool,
        reason-hash: (buff 32)
    }
)

;; Track who voted on slash proposals
(define-map slash-votes {proposer: principal, target: principal, epoch: uint, voter: principal} bool)

;; Epoch results: which validators were selected
(define-map epoch-validators {epoch: uint, index: uint} principal)

;; ============================================
;; PRIVATE FUNCTIONS
;; ============================================

;; Calculate voting power based on stake and reputation
(define-private (calculate-voting-power (stake-amount uint) (reputation-score uint))
    (/ (* stake-amount reputation-score) u100)
)

;; Check if caller is a registered validator
(define-private (is-validator (account principal))
    (is-some (map-get? validators account))
)

;; Get validator's current stake (returns 0 if not registered)
(define-private (get-stake (account principal))
    (default-to u0 (get stake (map-get? validators account)))
)

;; Get validator's current reputation (returns 0 if not registered)
(define-private (get-reputation (account principal))
    (default-to u0 (get reputation (map-get? validators account)))
)

;; ============================================
;; PUBLIC FUNCTIONS
;; ============================================

;; Register as a validator with initial stake commitment
(define-public (register-validator (commitment-blocks uint))
    (let
        (
            (caller tx-sender)
            (current-block stacks-block-height)
        )
        ;; Check not already registered
        (asserts! (is-none (map-get? validators caller)) ERR_ALREADY_REGISTERED)

        ;; Register validator with zero initial stake
        (map-set validators caller
            {
                stake: u0,
                reputation: INITIAL_REPUTATION,
                registered-at: current-block,
                last-active-epoch: (var-get current-epoch),
                is-active: false,
                commitment-end-block: (+ current-block commitment-blocks)
            }
        )

        ;; Increment validator count
        (var-set validator-count (+ (var-get validator-count) u1))

        (ok true)
    )
)

;; Stake STX to increase voting weight
(define-public (stake (amount uint))
    (let
        (
            (caller tx-sender)
            (validator-data (unwrap! (map-get? validators caller) ERR_NOT_REGISTERED))
            (current-stake (get stake validator-data))
            (new-stake (+ current-stake amount))
        )
        ;; Validate amount
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)

        ;; Transfer STX to contract
        (try! (stx-transfer? amount caller (as-contract tx-sender)))

        ;; Update validator stake
        (map-set validators caller
            (merge validator-data {
                stake: new-stake,
                is-active: (>= new-stake MIN_STAKE)
            })
        )

        ;; Update total staked
        (var-set total-staked (+ (var-get total-staked) amount))

        (ok new-stake)
    )
)

;; Request to unstake (starts cooldown period)
(define-public (request-unstake (amount uint))
    (let
        (
            (caller tx-sender)
            (validator-data (unwrap! (map-get? validators caller) ERR_NOT_REGISTERED))
            (current-stake (get stake validator-data))
            (commitment-end (get commitment-end-block validator-data))
        )
        ;; Validate amount
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (<= amount current-stake) ERR_INSUFFICIENT_STAKE)

        ;; Check commitment period has ended
        (asserts! (>= stacks-block-height commitment-end) ERR_COOLDOWN_ACTIVE)

        ;; Check no pending unstake
        (asserts! (is-none (map-get? pending-unstakes caller)) ERR_COOLDOWN_ACTIVE)

        ;; Create pending unstake request
        (map-set pending-unstakes caller
            {
                amount: amount,
                unlock-block: (+ stacks-block-height COOLDOWN_PERIOD)
            }
        )

        ;; Reduce stake immediately (affects voting power)
        (map-set validators caller
            (merge validator-data {
                stake: (- current-stake amount),
                is-active: (>= (- current-stake amount) MIN_STAKE)
            })
        )

        ;; Update total staked
        (var-set total-staked (- (var-get total-staked) amount))

        (ok true)
    )
)

;; Complete unstake after cooldown period
(define-public (complete-unstake)
    (let
        (
            (caller tx-sender)
            (unstake-data (unwrap! (map-get? pending-unstakes caller) ERR_NO_STAKE_TO_WITHDRAW))
            (amount (get amount unstake-data))
            (unlock-block (get unlock-block unstake-data))
        )
        ;; Check cooldown has passed
        (asserts! (>= stacks-block-height unlock-block) ERR_COOLDOWN_ACTIVE)

        ;; Delete pending unstake record
        (map-delete pending-unstakes caller)

        ;; Transfer STX back to caller
        (try! (as-contract (stx-transfer? amount tx-sender caller)))

        (ok amount)
    )
)

;; Vote for a validator in the current epoch
(define-public (vote-for-validator (validator principal))
    (let
        (
            (caller tx-sender)
            (epoch (var-get current-epoch))
            (voter-data (unwrap! (map-get? validators caller) ERR_NOT_REGISTERED))
            (validator-data (unwrap! (map-get? validators validator) ERR_VALIDATOR_NOT_FOUND))
            (voting-power (calculate-voting-power (get stake voter-data) (get reputation voter-data)))
            (current-tally (default-to u0 (map-get? vote-tallies {validator: validator, epoch: epoch})))
        )
        ;; Check voting is active
        (asserts! (var-get voting-active) ERR_VOTING_CLOSED)

        ;; Check voter has minimum stake
        (asserts! (>= (get stake voter-data) MIN_STAKE) ERR_INSUFFICIENT_STAKE)

        ;; Check validator is active
        (asserts! (get is-active validator-data) ERR_VALIDATOR_NOT_FOUND)

        ;; Check hasn't voted this epoch
        (asserts! (is-none (map-get? votes {voter: caller, epoch: epoch})) ERR_ALREADY_VOTED)

        ;; Record vote
        (map-set votes {voter: caller, epoch: epoch} validator)

        ;; Update vote tally
        (map-set vote-tallies {validator: validator, epoch: epoch} (+ current-tally voting-power))

        ;; Update voter's last active epoch
        (map-set validators caller
            (merge voter-data {last-active-epoch: epoch})
        )

        (ok voting-power)
    )
)

;; Propose slashing a validator for misbehavior
(define-public (propose-slash (target principal) (reason-hash (buff 32)))
    (let
        (
            (caller tx-sender)
            (epoch (var-get current-epoch))
            (caller-data (unwrap! (map-get? validators caller) ERR_NOT_REGISTERED))
            (target-data (unwrap! (map-get? validators target) ERR_VALIDATOR_NOT_FOUND))
        )
        ;; Cannot slash self
        (asserts! (not (is-eq caller target)) ERR_CANNOT_SLASH_SELF)

        ;; Proposer must have minimum stake
        (asserts! (>= (get stake caller-data) MIN_STAKE) ERR_INSUFFICIENT_STAKE)

        ;; Target must be active
        (asserts! (get is-active target-data) ERR_VALIDATOR_NOT_FOUND)

        ;; Create slash proposal
        (map-set slash-proposals {proposer: caller, target: target, epoch: epoch}
            {
                votes-for: u0,
                votes-against: u0,
                executed: false,
                reason-hash: reason-hash
            }
        )

        (ok true)
    )
)

;; Vote on a slash proposal
(define-public (vote-on-slash (proposer principal) (target principal) (vote-for bool))
    (let
        (
            (caller tx-sender)
            (epoch (var-get current-epoch))
            (voter-data (unwrap! (map-get? validators caller) ERR_NOT_REGISTERED))
            (proposal (unwrap! (map-get? slash-proposals {proposer: proposer, target: target, epoch: epoch}) ERR_VALIDATOR_NOT_FOUND))
            (voting-power (calculate-voting-power (get stake voter-data) (get reputation voter-data)))
        )
        ;; Check voter has minimum stake
        (asserts! (>= (get stake voter-data) MIN_STAKE) ERR_INSUFFICIENT_STAKE)

        ;; Check hasn't voted on this proposal
        (asserts! (is-none (map-get? slash-votes {proposer: proposer, target: target, epoch: epoch, voter: caller})) ERR_ALREADY_VOTED)

        ;; Check proposal not executed
        (asserts! (not (get executed proposal)) ERR_VOTING_CLOSED)

        ;; Record vote
        (map-set slash-votes {proposer: proposer, target: target, epoch: epoch, voter: caller} true)

        ;; Update proposal tallies
        (map-set slash-proposals {proposer: proposer, target: target, epoch: epoch}
            (if vote-for
                (merge proposal {votes-for: (+ (get votes-for proposal) voting-power)})
                (merge proposal {votes-against: (+ (get votes-against proposal) voting-power)})
            )
        )

        (ok true)
    )
)

;; Execute slash if proposal passed (votes-for > votes-against)
(define-public (execute-slash (proposer principal) (target principal) (slash-epoch uint))
    (let
        (
            (proposal (unwrap! (map-get? slash-proposals {proposer: proposer, target: target, epoch: slash-epoch}) ERR_VALIDATOR_NOT_FOUND))
            (target-data (unwrap! (map-get? validators target) ERR_VALIDATOR_NOT_FOUND))
            (current-stake (get stake target-data))
            (current-reputation (get reputation target-data))
            (slash-amount (/ (* current-stake SLASH_PERCENTAGE) u100))
            (reputation-penalty (/ current-reputation u2))
        )
        ;; Check proposal passed
        (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR_NOT_AUTHORIZED)

        ;; Check not already executed
        (asserts! (not (get executed proposal)) ERR_ALREADY_VOTED)

        ;; Mark as executed
        (map-set slash-proposals {proposer: proposer, target: target, epoch: slash-epoch}
            (merge proposal {executed: true})
        )

        ;; Apply slash to validator
        (map-set validators target
            (merge target-data {
                stake: (- current-stake slash-amount),
                reputation: (- current-reputation reputation-penalty),
                is-active: (>= (- current-stake slash-amount) MIN_STAKE)
            })
        )

        ;; Update total staked (slashed amount is burned/locked)
        (var-set total-staked (- (var-get total-staked) slash-amount))

        (ok slash-amount)
    )
)

;; Advance to next epoch (can be called by anyone after epoch length)
(define-public (advance-epoch)
    (let
        (
            (epoch (var-get current-epoch))
            (new-epoch (+ epoch u1))
        )
        ;; Increment epoch
        (var-set current-epoch new-epoch)

        (ok new-epoch)
    )
)

;; Admin: Set voting active/inactive
(define-public (set-voting-active (active bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (var-set voting-active active)
        (ok true)
    )
)

;; Admin: Set active validator set size
(define-public (set-active-set-size (size uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (<= size MAX_VALIDATORS) ERR_INVALID_AMOUNT)
        (var-set active-set-size size)
        (ok true)
    )
)

;; Boost reputation for active participation (called internally or by admin)
(define-public (reward-participation (validator principal) (bonus uint))
    (let
        (
            (validator-data (unwrap! (map-get? validators validator) ERR_VALIDATOR_NOT_FOUND))
            (current-rep (get reputation validator-data))
            (new-rep (if (> (+ current-rep bonus) MAX_REPUTATION)
                        MAX_REPUTATION
                        (+ current-rep bonus)))
        )
        ;; Only contract owner can reward
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)

        (map-set validators validator
            (merge validator-data {reputation: new-rep})
        )

        (ok new-rep)
    )
)

;; ============================================
;; READ-ONLY FUNCTIONS
;; ============================================

;; Get validator info
(define-read-only (get-validator-info (validator principal))
    (map-get? validators validator)
)

;; Get current epoch
(define-read-only (get-current-epoch)
    (var-get current-epoch)
)

;; Get total staked amount
(define-read-only (get-total-staked)
    (var-get total-staked)
)

;; Get validator count
(define-read-only (get-validator-count)
    (var-get validator-count)
)

;; Get voting power for a validator
(define-read-only (get-voting-power (validator principal))
    (match (map-get? validators validator)
        data (ok (calculate-voting-power (get stake data) (get reputation data)))
        ERR_VALIDATOR_NOT_FOUND
    )
)

;; Get vote tally for a validator in an epoch
(define-read-only (get-vote-tally (validator principal) (epoch uint))
    (default-to u0 (map-get? vote-tallies {validator: validator, epoch: epoch}))
)

;; Check if address has voted in current epoch
(define-read-only (has-voted (voter principal))
    (is-some (map-get? votes {voter: voter, epoch: (var-get current-epoch)}))
)

;; Get pending unstake info
(define-read-only (get-pending-unstake (account principal))
    (map-get? pending-unstakes account)
)

;; Get slash proposal info
(define-read-only (get-slash-proposal (proposer principal) (target principal) (epoch uint))
    (map-get? slash-proposals {proposer: proposer, target: target, epoch: epoch})
)

;; Check if voting is active
(define-read-only (is-voting-active)
    (var-get voting-active)
)

;; Get active set size
(define-read-only (get-active-set-size)
    (var-get active-set-size)
)

;; Get minimum stake requirement
(define-read-only (get-min-stake)
    MIN_STAKE
)

;; Check if an address is an active validator
(define-read-only (is-active-validator (validator principal))
    (match (map-get? validators validator)
        data (get is-active data)
        false
    )
)
