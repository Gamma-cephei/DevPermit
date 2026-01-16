;; title: DevPermit
;; version: 1.0.0
;; summary: Transparent development voting platform for land-use authorization and construction permit approvals
;; description: A multi-stage approval workflow system with oracle-verified compliance for construction permits

;; =====================================================
;; TRAITS
;; =====================================================

;; =====================================================
;; CONSTANTS
;; =====================================================

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-PERMIT (err u101))
(define-constant ERR-INVALID-STAGE (err u102))
(define-constant ERR-ALREADY-VOTED (err u103))
(define-constant ERR-VOTING-CLOSED (err u104))
(define-constant ERR-INVALID-STATUS (err u105))
(define-constant ERR-ORACLE-NOT-SET (err u106))
(define-constant ERR-COMPLIANCE-NOT-VERIFIED (err u107))
(define-constant ERR-INSUFFICIENT-VOTES (err u108))
(define-constant ERR-PERMIT-EXISTS (err u109))
(define-constant ERR-INVALID-REVIEWER (err u110))
(define-constant ERR-STAGE-NOT-COMPLETE (err u111))

;; Permit stages
(define-constant STAGE-SUBMISSION u1)
(define-constant STAGE-INITIAL-REVIEW u2)
(define-constant STAGE-PUBLIC-COMMENT u3)
(define-constant STAGE-COMPLIANCE-CHECK u4)
(define-constant STAGE-FINAL-VOTE u5)
(define-constant STAGE-APPROVED u6)
(define-constant STAGE-REJECTED u7)

;; Permit types
(define-constant PERMIT-TYPE-RESIDENTIAL u1)
(define-constant PERMIT-TYPE-COMMERCIAL u2)
(define-constant PERMIT-TYPE-INDUSTRIAL u3)
(define-constant PERMIT-TYPE-MIXED-USE u4)

;; Voting thresholds
(define-constant APPROVAL-THRESHOLD u60) ;; 60% approval required
(define-constant MIN-VOTES-REQUIRED u3)   ;; Minimum votes for decision
(define-constant PUBLIC-COMMENT-PERIOD u144) ;; ~1 day in blocks

;; =====================================================
;; DATA VARIABLES
;; =====================================================

;; Contract administrator
(define-data-var contract-admin principal tx-sender)

;; Oracle address for compliance verification
(define-data-var compliance-oracle (optional principal) none)

;; Permit counter
(define-data-var permit-counter uint u0)

;; =====================================================
;; DATA MAPS
;; =====================================================

;; Main permit storage
(define-map permits
  { permit-id: uint }
  {
    applicant: principal,
    permit-type: uint,
    location-hash: (buff 32),        ;; Hash of location data (lat/long/address)
    description: (string-utf8 256),
    current-stage: uint,
    submission-block: uint,
    last-stage-change: uint,
    votes-for: uint,
    votes-against: uint,
    compliance-verified: bool,
    compliance-score: uint,          ;; 0-100 score from oracle
    is-active: bool
  }
)

;; Authorized reviewers (planning committee members)
(define-map authorized-reviewers
  { reviewer: principal }
  {
    is-active: bool,
    review-count: uint,
    added-block: uint
  }
)

;; Track votes per permit per voter
(define-map permit-votes
  { permit-id: uint, voter: principal }
  {
    vote: bool,                      ;; true = approve, false = reject
    vote-block: uint,
    stage-voted: uint
  }
)

;; Public comments on permits
(define-map permit-comments
  { permit-id: uint, comment-id: uint }
  {
    commenter: principal,
    comment-hash: (buff 32),         ;; Hash of comment content stored off-chain
    block-height: uint,
    is-support: bool
  }
)

;; Comment counter per permit
(define-map permit-comment-count
  { permit-id: uint }
  { count: uint }
)

;; Stage transition history
(define-map stage-history
  { permit-id: uint, stage: uint }
  {
    entered-block: uint,
    exited-block: uint,
    transitioned-by: principal
  }
)

;; =====================================================
;; PRIVATE FUNCTIONS
;; =====================================================

;; Check if caller is admin
(define-private (is-admin)
  (is-eq tx-sender (var-get contract-admin))
)

;; Check if caller is authorized reviewer
(define-private (is-authorized-reviewer (reviewer principal))
  (match (map-get? authorized-reviewers { reviewer: reviewer })
    reviewer-data (get is-active reviewer-data)
    false
  )
)

;; Check if caller is oracle
(define-private (is-oracle)
  (match (var-get compliance-oracle)
    oracle-addr (is-eq tx-sender oracle-addr)
    false
  )
)

;; Calculate approval percentage (returns 0-100)
(define-private (calculate-approval-percentage (votes-for uint) (votes-against uint))
  (let (
    (total-votes (+ votes-for votes-against))
  )
    (if (is-eq total-votes u0)
      u0
      (/ (* votes-for u100) total-votes)
    )
  )
)

;; =====================================================
;; PUBLIC FUNCTIONS
;; =====================================================

;; Submit a new permit application
(define-public (submit-permit
  (permit-type uint)
  (location-hash (buff 32))
  (description (string-utf8 256))
)
  (let (
    (new-permit-id (+ (var-get permit-counter) u1))
  )
    ;; Validate permit type
    (asserts! (and (>= permit-type PERMIT-TYPE-RESIDENTIAL)
                   (<= permit-type PERMIT-TYPE-MIXED-USE))
              ERR-INVALID-STATUS)

    ;; Create permit
    (map-set permits
      { permit-id: new-permit-id }
      {
        applicant: tx-sender,
        permit-type: permit-type,
        location-hash: location-hash,
        description: description,
        current-stage: STAGE-SUBMISSION,
        submission-block: stacks-block-height,
        last-stage-change: stacks-block-height,
        votes-for: u0,
        votes-against: u0,
        compliance-verified: false,
        compliance-score: u0,
        is-active: true
      }
    )

    ;; Record stage history
    (map-set stage-history
      { permit-id: new-permit-id, stage: STAGE-SUBMISSION }
      {
        entered-block: stacks-block-height,
        exited-block: u0,
        transitioned-by: tx-sender
      }
    )

    ;; Initialize comment counter
    (map-set permit-comment-count
      { permit-id: new-permit-id }
      { count: u0 }
    )

    ;; Update counter
    (var-set permit-counter new-permit-id)

    (ok new-permit-id)
  )
)

;; Advance permit to next stage (admin/reviewer only)
(define-public (advance-stage (permit-id uint))
  (let (
    (permit (unwrap! (map-get? permits { permit-id: permit-id }) ERR-INVALID-PERMIT))
    (current-stage (get current-stage permit))
  )
    ;; Must be admin or authorized reviewer
    (asserts! (or (is-admin) (is-authorized-reviewer tx-sender)) ERR-NOT-AUTHORIZED)

    ;; Permit must be active
    (asserts! (get is-active permit) ERR-INVALID-STATUS)

    ;; Cannot advance beyond final vote stage manually
    (asserts! (< current-stage STAGE-FINAL-VOTE) ERR-INVALID-STAGE)

    ;; Stage-specific validations
    (asserts! (or
      ;; Submission -> Initial Review: no special requirements
      (is-eq current-stage STAGE-SUBMISSION)
      ;; Initial Review -> Public Comment: no special requirements
      (is-eq current-stage STAGE-INITIAL-REVIEW)
      ;; Public Comment -> Compliance: must wait for comment period
      (and (is-eq current-stage STAGE-PUBLIC-COMMENT)
           (>= (- stacks-block-height (get last-stage-change permit)) PUBLIC-COMMENT-PERIOD))
      ;; Compliance -> Final Vote: must be verified
      (and (is-eq current-stage STAGE-COMPLIANCE-CHECK)
           (get compliance-verified permit))
    ) ERR-STAGE-NOT-COMPLETE)

    ;; Record exit from current stage
    (map-set stage-history
      { permit-id: permit-id, stage: current-stage }
      (merge (default-to
        { entered-block: u0, exited-block: u0, transitioned-by: tx-sender }
        (map-get? stage-history { permit-id: permit-id, stage: current-stage }))
        { exited-block: stacks-block-height }
      )
    )

    ;; Update permit stage
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        current-stage: (+ current-stage u1),
        last-stage-change: stacks-block-height
      })
    )

    ;; Record entry to new stage
    (map-set stage-history
      { permit-id: permit-id, stage: (+ current-stage u1) }
      {
        entered-block: stacks-block-height,
        exited-block: u0,
        transitioned-by: tx-sender
      }
    )

    (ok (+ current-stage u1))
  )
)

;; Cast vote on a permit (reviewers only, during final vote stage)
(define-public (cast-vote (permit-id uint) (approve bool))
  (let (
    (permit (unwrap! (map-get? permits { permit-id: permit-id }) ERR-INVALID-PERMIT))
  )
    ;; Must be authorized reviewer
    (asserts! (is-authorized-reviewer tx-sender) ERR-NOT-AUTHORIZED)

    ;; Must be in final vote stage
    (asserts! (is-eq (get current-stage permit) STAGE-FINAL-VOTE) ERR-VOTING-CLOSED)

    ;; Permit must be active
    (asserts! (get is-active permit) ERR-INVALID-STATUS)

    ;; Check if already voted
    (asserts! (is-none (map-get? permit-votes { permit-id: permit-id, voter: tx-sender })) ERR-ALREADY-VOTED)

    ;; Record vote
    (map-set permit-votes
      { permit-id: permit-id, voter: tx-sender }
      {
        vote: approve,
        vote-block: stacks-block-height,
        stage-voted: STAGE-FINAL-VOTE
      }
    )

    ;; Update vote counts
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        votes-for: (if approve (+ (get votes-for permit) u1) (get votes-for permit)),
        votes-against: (if (not approve) (+ (get votes-against permit) u1) (get votes-against permit))
      })
    )

    ;; Update reviewer stats
    (match (map-get? authorized-reviewers { reviewer: tx-sender })
      reviewer-data (map-set authorized-reviewers
        { reviewer: tx-sender }
        (merge reviewer-data { review-count: (+ (get review-count reviewer-data) u1) })
      )
      false
    )

    (ok true)
  )
)

;; Finalize permit decision (after sufficient votes)
(define-public (finalize-permit (permit-id uint))
  (let (
    (permit (unwrap! (map-get? permits { permit-id: permit-id }) ERR-INVALID-PERMIT))
    (votes-for (get votes-for permit))
    (votes-against (get votes-against permit))
    (total-votes (+ votes-for votes-against))
    (approval-pct (calculate-approval-percentage votes-for votes-against))
  )
    ;; Must be admin or authorized reviewer
    (asserts! (or (is-admin) (is-authorized-reviewer tx-sender)) ERR-NOT-AUTHORIZED)

    ;; Must be in final vote stage
    (asserts! (is-eq (get current-stage permit) STAGE-FINAL-VOTE) ERR-INVALID-STAGE)

    ;; Must have minimum votes
    (asserts! (>= total-votes MIN-VOTES-REQUIRED) ERR-INSUFFICIENT-VOTES)

    ;; Determine final status
    (let (
      (final-stage (if (>= approval-pct APPROVAL-THRESHOLD) STAGE-APPROVED STAGE-REJECTED))
    )
      ;; Record exit from final vote stage
      (map-set stage-history
        { permit-id: permit-id, stage: STAGE-FINAL-VOTE }
        (merge (default-to
          { entered-block: u0, exited-block: u0, transitioned-by: tx-sender }
          (map-get? stage-history { permit-id: permit-id, stage: STAGE-FINAL-VOTE }))
          { exited-block: stacks-block-height }
        )
      )

      ;; Update permit with final status
      (map-set permits
        { permit-id: permit-id }
        (merge permit {
          current-stage: final-stage,
          last-stage-change: stacks-block-height,
          is-active: false
        })
      )

      ;; Record final stage
      (map-set stage-history
        { permit-id: permit-id, stage: final-stage }
        {
          entered-block: stacks-block-height,
          exited-block: u0,
          transitioned-by: tx-sender
        }
      )

      (ok final-stage)
    )
  )
)

;; Add public comment during public comment stage
(define-public (add-comment (permit-id uint) (comment-hash (buff 32)) (is-support bool))
  (let (
    (permit (unwrap! (map-get? permits { permit-id: permit-id }) ERR-INVALID-PERMIT))
    (comment-data (default-to { count: u0 } (map-get? permit-comment-count { permit-id: permit-id })))
    (new-comment-id (+ (get count comment-data) u1))
  )
    ;; Must be in public comment stage
    (asserts! (is-eq (get current-stage permit) STAGE-PUBLIC-COMMENT) ERR-INVALID-STAGE)

    ;; Permit must be active
    (asserts! (get is-active permit) ERR-INVALID-STATUS)

    ;; Store comment
    (map-set permit-comments
      { permit-id: permit-id, comment-id: new-comment-id }
      {
        commenter: tx-sender,
        comment-hash: comment-hash,
        block-height: stacks-block-height,
        is-support: is-support
      }
    )

    ;; Update comment count
    (map-set permit-comment-count
      { permit-id: permit-id }
      { count: new-comment-id }
    )

    (ok new-comment-id)
  )
)

;; Oracle: Submit compliance verification
(define-public (submit-compliance-verification (permit-id uint) (is-compliant bool) (score uint))
  (let (
    (permit (unwrap! (map-get? permits { permit-id: permit-id }) ERR-INVALID-PERMIT))
  )
    ;; Must be the oracle
    (asserts! (is-oracle) ERR-NOT-AUTHORIZED)

    ;; Must be in compliance check stage
    (asserts! (is-eq (get current-stage permit) STAGE-COMPLIANCE-CHECK) ERR-INVALID-STAGE)

    ;; Permit must be active
    (asserts! (get is-active permit) ERR-INVALID-STATUS)

    ;; Score must be 0-100
    (asserts! (<= score u100) ERR-INVALID-STATUS)

    ;; Update permit with compliance data
    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        compliance-verified: is-compliant,
        compliance-score: score
      })
    )

    (ok true)
  )
)

;; =====================================================
;; ADMIN FUNCTIONS
;; =====================================================

;; Set compliance oracle address
(define-public (set-oracle (oracle-address principal))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (var-set compliance-oracle (some oracle-address))
    (ok true)
  )
)

;; Add authorized reviewer
(define-public (add-reviewer (reviewer principal))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (map-set authorized-reviewers
      { reviewer: reviewer }
      {
        is-active: true,
        review-count: u0,
        added-block: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Remove authorized reviewer
(define-public (remove-reviewer (reviewer principal))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (match (map-get? authorized-reviewers { reviewer: reviewer })
      reviewer-data (begin
        (map-set authorized-reviewers
          { reviewer: reviewer }
          (merge reviewer-data { is-active: false })
        )
        (ok true)
      )
      ERR-INVALID-REVIEWER
    )
  )
)

;; Transfer admin rights
(define-public (transfer-admin (new-admin principal))
  (begin
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; Cancel a permit (admin only, for exceptional cases)
(define-public (cancel-permit (permit-id uint))
  (let (
    (permit (unwrap! (map-get? permits { permit-id: permit-id }) ERR-INVALID-PERMIT))
  )
    (asserts! (is-admin) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active permit) ERR-INVALID-STATUS)

    (map-set permits
      { permit-id: permit-id }
      (merge permit {
        is-active: false,
        current-stage: STAGE-REJECTED
      })
    )

    (ok true)
  )
)

;; =====================================================
;; READ-ONLY FUNCTIONS
;; =====================================================

;; Get permit details
(define-read-only (get-permit (permit-id uint))
  (map-get? permits { permit-id: permit-id })
)

;; Get permit stage as human-readable string
(define-read-only (get-stage-name (stage uint))
  (if (is-eq stage STAGE-SUBMISSION) "Submission"
    (if (is-eq stage STAGE-INITIAL-REVIEW) "Initial Review"
      (if (is-eq stage STAGE-PUBLIC-COMMENT) "Public Comment"
        (if (is-eq stage STAGE-COMPLIANCE-CHECK) "Compliance Check"
          (if (is-eq stage STAGE-FINAL-VOTE) "Final Vote"
            (if (is-eq stage STAGE-APPROVED) "Approved"
              (if (is-eq stage STAGE-REJECTED) "Rejected"
                "Unknown")))))))
)

;; Get total permits count
(define-read-only (get-permit-count)
  (var-get permit-counter)
)

;; Check if address is authorized reviewer
(define-read-only (is-reviewer (address principal))
  (is-authorized-reviewer address)
)

;; Get reviewer info
(define-read-only (get-reviewer-info (reviewer principal))
  (map-get? authorized-reviewers { reviewer: reviewer })
)

;; Get vote for a specific permit and voter
(define-read-only (get-vote (permit-id uint) (voter principal))
  (map-get? permit-votes { permit-id: permit-id, voter: voter })
)

;; Get comment details
(define-read-only (get-comment (permit-id uint) (comment-id uint))
  (map-get? permit-comments { permit-id: permit-id, comment-id: comment-id })
)

;; Get comment count for a permit
(define-read-only (get-comment-count (permit-id uint))
  (default-to { count: u0 } (map-get? permit-comment-count { permit-id: permit-id }))
)

;; Get stage history for a permit
(define-read-only (get-stage-history (permit-id uint) (stage uint))
  (map-get? stage-history { permit-id: permit-id, stage: stage })
)

;; Get current oracle address
(define-read-only (get-oracle)
  (var-get compliance-oracle)
)

;; Get contract admin
(define-read-only (get-admin)
  (var-get contract-admin)
)

;; Check permit approval status with vote details
(define-read-only (get-permit-vote-summary (permit-id uint))
  (match (map-get? permits { permit-id: permit-id })
    permit (ok {
      votes-for: (get votes-for permit),
      votes-against: (get votes-against permit),
      total-votes: (+ (get votes-for permit) (get votes-against permit)),
      approval-percentage: (calculate-approval-percentage (get votes-for permit) (get votes-against permit)),
      threshold-met: (>= (calculate-approval-percentage (get votes-for permit) (get votes-against permit)) APPROVAL-THRESHOLD),
      min-votes-met: (>= (+ (get votes-for permit) (get votes-against permit)) MIN-VOTES-REQUIRED)
    })
    ERR-INVALID-PERMIT
  )
)

;; Check if permit can be finalized
(define-read-only (can-finalize-permit (permit-id uint))
  (match (map-get? permits { permit-id: permit-id })
    permit (and
      (is-eq (get current-stage permit) STAGE-FINAL-VOTE)
      (get is-active permit)
      (>= (+ (get votes-for permit) (get votes-against permit)) MIN-VOTES-REQUIRED)
    )
    false
  )
)

;; Get permit type name
(define-read-only (get-permit-type-name (permit-type uint))
  (if (is-eq permit-type PERMIT-TYPE-RESIDENTIAL) "Residential"
    (if (is-eq permit-type PERMIT-TYPE-COMMERCIAL) "Commercial"
      (if (is-eq permit-type PERMIT-TYPE-INDUSTRIAL) "Industrial"
        (if (is-eq permit-type PERMIT-TYPE-MIXED-USE) "Mixed Use"
          "Unknown"))))
)
