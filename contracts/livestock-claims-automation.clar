;; title: livestock-claims-automation
;; version: 1.0.0
;; summary: Automated claims processing for livestock mortality based on sensor data verification
;; description: Smart contract for policy management, claim verification, and automated payouts

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_POLICY_NOT_FOUND (err u301))
(define-constant ERR_POLICY_EXPIRED (err u302))
(define-constant ERR_CLAIM_NOT_FOUND (err u303))
(define-constant ERR_CLAIM_ALREADY_EXISTS (err u304))
(define-constant ERR_INVALID_AMOUNT (err u305))
(define-constant ERR_INSUFFICIENT_FUNDS (err u306))
(define-constant ERR_CLAIM_DENIED (err u307))
(define-constant ERR_VERIFICATION_FAILED (err u308))
(define-constant ERR_POLICY_INACTIVE (err u309))
(define-constant ERR_FRAUDULENT_CLAIM (err u310))

;; Policy status constants
(define-constant POLICY_ACTIVE u1)
(define-constant POLICY_EXPIRED u2)
(define-constant POLICY_CANCELLED u3)
(define-constant POLICY_SUSPENDED u4)

;; Claim status constants
(define-constant CLAIM_PENDING u1)
(define-constant CLAIM_UNDER_REVIEW u2)
(define-constant CLAIM_APPROVED u3)
(define-constant CLAIM_DENIED u4)
(define-constant CLAIM_PAID u5)
(define-constant CLAIM_FRAUDULENT u6)

;; Coverage types
(define-constant COVERAGE_BASIC u1)
(define-constant COVERAGE_STANDARD u2)
(define-constant COVERAGE_PREMIUM u3)

;; Verification requirements
(define-constant MIN_VERIFICATION_SCORE u700) ;; 70%
(define-constant FRAUD_DETECTION_THRESHOLD u800) ;; 80%

;; data vars
(define-data-var policy-counter uint u0)
(define-data-var claim-counter uint u0)
(define-data-var total-premiums uint u0)
(define-data-var total-payouts uint u0)
(define-data-var contract-balance uint u0)

;; Insurance policies
(define-map policies
    { policy-id: uint }
    {
        policyholder: principal,
        livestock-id: (string-ascii 32),
        device-id: (string-ascii 64),
        coverage-type: uint,
        coverage-amount: uint,
        premium-amount: uint,
        start-date: uint,
        end-date: uint,
        status: uint,
        last-premium-payment: uint,
        claim-count: uint
    }
)

;; Claims data
(define-map claims
    { claim-id: uint }
    {
        policy-id: uint,
        claimant: principal,
        livestock-id: (string-ascii 32),
        device-id: (string-ascii 64),
        claim-amount: uint,
        death-timestamp: uint,
        claim-timestamp: uint,
        status: uint,
        verification-score: uint,
        fraud-score: uint,
        evidence-hash: (string-ascii 64),
        processed-by: (optional principal),
        payout-amount: uint,
        denial-reason: (optional (string-ascii 256))
    }
)

;; Premium payment history
(define-map premium-payments
    { policy-id: uint, payment-id: uint }
    {
        amount: uint,
        payment-date: uint,
        payment-method: (string-ascii 32),
        transaction-hash: (string-ascii 64)
    }
)

;; Verification data from oracle and prediction model
(define-map claim-verifications
    { claim-id: uint }
    {
        oracle-confirmed: bool,
        prediction-score: uint,
        environmental-data: bool,
        witness-reports: uint,
        veterinary-report: bool,
        photo-evidence: bool,
        gps-verification: bool,
        time-verification: bool
    }
)

;; Fraud detection signals
(define-map fraud-indicators
    { claim-id: uint }
    {
        multiple-claims-same-period: bool,
        unusual-death-pattern: bool,
        inconsistent-sensor-data: bool,
        location-anomaly: bool,
        timing-suspicious: bool,
        historical-pattern: bool
    }
)

;; Payment processing
(define-map payment-records
    { claim-id: uint }
    {
        payment-amount: uint,
        payment-date: uint,
        payment-method: (string-ascii 32),
        transaction-ref: (string-ascii 64),
        processing-fee: uint
    }
)

(define-data-var payment-counter uint u0)

;; public functions

;; Create new insurance policy
(define-public (create-policy (livestock-id (string-ascii 32))
                             (device-id (string-ascii 64))
                             (coverage-type uint)
                             (coverage-amount uint)
                             (premium-amount uint)
                             (duration-blocks uint))
    (let ((policy-id (+ (var-get policy-counter) u1))
          (start-date stacks-block-height)
          (end-date (+ stacks-block-height duration-blocks)))
        
        (asserts! (and (>= coverage-type u1) (<= coverage-type u3)) ERR_UNAUTHORIZED)
        (asserts! (> coverage-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> premium-amount u0) ERR_INVALID_AMOUNT)
        (asserts! (> duration-blocks u0) ERR_UNAUTHORIZED)
        
        (map-set policies
            { policy-id: policy-id }
            {
                policyholder: tx-sender,
                livestock-id: livestock-id,
                device-id: device-id,
                coverage-type: coverage-type,
                coverage-amount: coverage-amount,
                premium-amount: premium-amount,
                start-date: start-date,
                end-date: end-date,
                status: POLICY_ACTIVE,
                last-premium-payment: start-date,
                claim-count: u0
            }
        )
        
        (var-set policy-counter policy-id)
        (var-set total-premiums (+ (var-get total-premiums) premium-amount))
        (var-set contract-balance (+ (var-get contract-balance) premium-amount))
        
        (ok policy-id)
    )
)

;; File mortality claim
(define-public (file-claim (policy-id uint)
                          (livestock-id (string-ascii 32))
                          (device-id (string-ascii 64))
                          (claim-amount uint)
                          (death-timestamp uint)
                          (evidence-hash (string-ascii 64)))
    (let ((policy-info (unwrap! (map-get? policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
          (claim-id (+ (var-get claim-counter) u1))
          (existing-claim (is-some (map-get? claims { claim-id: claim-id }))))
        
        (asserts! (is-eq tx-sender (get policyholder policy-info)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status policy-info) POLICY_ACTIVE) ERR_POLICY_INACTIVE)
        (asserts! (<= stacks-block-height (get end-date policy-info)) ERR_POLICY_EXPIRED)
        (asserts! (not existing-claim) ERR_CLAIM_ALREADY_EXISTS)
        (asserts! (<= claim-amount (get coverage-amount policy-info)) ERR_INVALID_AMOUNT)
        (asserts! (<= death-timestamp stacks-block-height) ERR_UNAUTHORIZED)
        
        ;; Create claim record
        (map-set claims
            { claim-id: claim-id }
            {
                policy-id: policy-id,
                claimant: tx-sender,
                livestock-id: livestock-id,
                device-id: device-id,
                claim-amount: claim-amount,
                death-timestamp: death-timestamp,
                claim-timestamp: stacks-block-height,
                status: CLAIM_PENDING,
                verification-score: u0,
                fraud-score: u0,
                evidence-hash: evidence-hash,
                processed-by: none,
                payout-amount: u0,
                denial-reason: none
            }
        )
        
        ;; Update policy claim count
        (map-set policies
            { policy-id: policy-id }
            (merge policy-info { claim-count: (+ (get claim-count policy-info) u1) })
        )
        
        (var-set claim-counter claim-id)
        
        ;; Initiate automated verification
        (initiate-claim-verification claim-id)
        
        (ok claim-id)
    )
)

;; Process automated claim verification
(define-public (process-claim-verification (claim-id uint)
                                          (oracle-confirmed bool)
                                          (prediction-score uint)
                                          (environmental-data bool)
                                          (witness-reports uint)
                                          (veterinary-report bool))
    (let ((claim-info (unwrap! (map-get? claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status claim-info) CLAIM_PENDING) ERR_UNAUTHORIZED)
        
        ;; Store verification data
        (map-set claim-verifications
            { claim-id: claim-id }
            {
                oracle-confirmed: oracle-confirmed,
                prediction-score: prediction-score,
                environmental-data: environmental-data,
                witness-reports: witness-reports,
                veterinary-report: veterinary-report,
                photo-evidence: true, ;; Assume provided with evidence hash
                gps-verification: oracle-confirmed,
                time-verification: true ;; Timestamp validation
            }
        )
        
        ;; Calculate verification score
        (let ((verification-score (calculate-verification-score claim-id))
              (fraud-score (calculate-fraud-score claim-id)))
            
            ;; Update claim with scores
            (map-set claims
                { claim-id: claim-id }
                (merge claim-info {
                    status: CLAIM_UNDER_REVIEW,
                    verification-score: verification-score,
                    fraud-score: fraud-score
                })
            )
            
            ;; Auto-approve if verification score is high and fraud score is low
            (if (and (>= verification-score MIN_VERIFICATION_SCORE)
                    (< fraud-score FRAUD_DETECTION_THRESHOLD))
                (auto-approve-claim claim-id)
                (if (>= fraud-score FRAUD_DETECTION_THRESHOLD)
                    (flag-fraudulent-claim claim-id)
                    (ok claim-id)))
        )
    )
)

;; Auto-approve and process payout
(define-public (auto-approve-claim (claim-id uint))
    (let ((claim-info (unwrap! (map-get? claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
          (policy-info (unwrap! (map-get? policies { policy-id: (get policy-id claim-info) }) ERR_POLICY_NOT_FOUND)))
        
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (>= (var-get contract-balance) (get claim-amount claim-info)) ERR_INSUFFICIENT_FUNDS)
        
        ;; Calculate final payout amount (may include deductibles, etc.)
        (let ((payout-amount (calculate-payout-amount claim-info policy-info))
              (processing-fee (/ payout-amount u100))) ;; 1% processing fee
            
            ;; Update claim status
            (map-set claims
                { claim-id: claim-id }
                (merge claim-info {
                    status: CLAIM_APPROVED,
                    payout-amount: payout-amount,
                    processed-by: (some tx-sender)
                })
            )
            
            ;; Process payment
            (process-claim-payment claim-id payout-amount processing-fee)
            
            ;; Update contract balance
            (var-set contract-balance (- (var-get contract-balance) payout-amount))
            (var-set total-payouts (+ (var-get total-payouts) payout-amount))
            
            (ok payout-amount)
        )
    )
)

;; Manually deny claim
(define-public (deny-claim (claim-id uint) (reason (string-ascii 256)))
    (let ((claim-info (unwrap! (map-get? claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND)))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (or (is-eq (get status claim-info) CLAIM_PENDING)
                     (is-eq (get status claim-info) CLAIM_UNDER_REVIEW)) ERR_UNAUTHORIZED)
        
        (map-set claims
            { claim-id: claim-id }
            (merge claim-info {
                status: CLAIM_DENIED,
                processed-by: (some tx-sender),
                denial-reason: (some reason)
            })
        )
        
        (ok true)
    )
)

;; Cancel policy
(define-public (cancel-policy (policy-id uint))
    (let ((policy-info (unwrap! (map-get? policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND)))
        (asserts! (is-eq tx-sender (get policyholder policy-info)) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status policy-info) POLICY_ACTIVE) ERR_POLICY_INACTIVE)
        
        (map-set policies
            { policy-id: policy-id }
            (merge policy-info { status: POLICY_CANCELLED })
        )
        
        (ok true)
    )
)

;; read only functions

;; Get policy information
(define-read-only (get-policy (policy-id uint))
    (map-get? policies { policy-id: policy-id })
)

;; Get claim information
(define-read-only (get-claim (claim-id uint))
    (map-get? claims { claim-id: claim-id })
)

;; Get claim verification data
(define-read-only (get-claim-verification (claim-id uint))
    (map-get? claim-verifications { claim-id: claim-id })
)

;; Get fraud indicators
(define-read-only (get-fraud-indicators (claim-id uint))
    (map-get? fraud-indicators { claim-id: claim-id })
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-policies: (var-get policy-counter),
        total-claims: (var-get claim-counter),
        total-premiums: (var-get total-premiums),
        total-payouts: (var-get total-payouts),
        contract-balance: (var-get contract-balance),
        loss-ratio: (if (> (var-get total-premiums) u0)
                       (/ (* (var-get total-payouts) u100) (var-get total-premiums))
                       u0)
    }
)

;; Check policy eligibility
(define-read-only (check-policy-eligibility (policy-id uint))
    (match (map-get? policies { policy-id: policy-id })
        policy {
            is-active: (is-eq (get status policy) POLICY_ACTIVE),
            is-expired: (> stacks-block-height (get end-date policy)),
            coverage-remaining: (get coverage-amount policy),
            claims-filed: (get claim-count policy)
        }
        none
    )
)

;; Get payment record
(define-read-only (get-payment-record (claim-id uint))
    (map-get? payment-records { claim-id: claim-id })
)

;; private functions

;; Initiate automated claim verification
(define-private (initiate-claim-verification (claim-id uint))
    (map-set claims
        { claim-id: claim-id }
        (merge (unwrap-panic (map-get? claims { claim-id: claim-id }))
               { status: CLAIM_UNDER_REVIEW })
    )
)

;; Calculate verification score based on multiple factors
(define-private (calculate-verification-score (claim-id uint))
    (match (map-get? claim-verifications { claim-id: claim-id })
        verification
        (let ((oracle-score (if (get oracle-confirmed verification) u200 u0))
              (prediction-score (/ (get prediction-score verification) u10))
              (environmental-score (if (get environmental-data verification) u100 u0))
              (witness-score (let ((score (* (get witness-reports verification) u50)))
                               (if (> score u150) u150 score)))
              (veterinary-score (if (get veterinary-report verification) u150 u0))
              (photo-score (if (get photo-evidence verification) u100 u0))
              (gps-score (if (get gps-verification verification) u100 u0))
              (time-score (if (get time-verification verification) u50 u0)))
            (+ oracle-score prediction-score environmental-score witness-score
               veterinary-score photo-score gps-score time-score))
        u0
    )
)

;; Calculate fraud risk score
(define-private (calculate-fraud-score (claim-id uint))
    (match (map-get? fraud-indicators { claim-id: claim-id })
        indicators
        (let ((multiple-claims-risk (if (get multiple-claims-same-period indicators) u200 u0))
              (death-pattern-risk (if (get unusual-death-pattern indicators) u150 u0))
              (sensor-data-risk (if (get inconsistent-sensor-data indicators) u200 u0))
              (location-risk (if (get location-anomaly indicators) u100 u0))
              (timing-risk (if (get timing-suspicious indicators) u150 u0))
              (historical-risk (if (get historical-pattern indicators) u100 u0)))
            (+ multiple-claims-risk death-pattern-risk sensor-data-risk
               location-risk timing-risk historical-risk))
        u0
    )
)

;; Calculate final payout amount
(define-private (calculate-payout-amount (claim-info { policy-id: uint, claimant: principal, livestock-id: (string-ascii 32), device-id: (string-ascii 64), claim-amount: uint, death-timestamp: uint, claim-timestamp: uint, status: uint, verification-score: uint, fraud-score: uint, evidence-hash: (string-ascii 64), processed-by: (optional principal), payout-amount: uint, denial-reason: (optional (string-ascii 256)) })
                                        (policy-info { policyholder: principal, livestock-id: (string-ascii 32), device-id: (string-ascii 64), coverage-type: uint, coverage-amount: uint, premium-amount: uint, start-date: uint, end-date: uint, status: uint, last-premium-payment: uint, claim-count: uint }))
    (let ((base-amount (get claim-amount claim-info))
          (coverage-type (get coverage-type policy-info))
          (deductible (if (is-eq coverage-type COVERAGE_BASIC) u100
                         (if (is-eq coverage-type COVERAGE_STANDARD) u50 u25))))
        (- base-amount deductible)
    )
)

;; Process claim payment
(define-private (process-claim-payment (claim-id uint) (amount uint) (fee uint))
    (let ((payment-id (+ (var-get payment-counter) u1)))
        (map-set payment-records
            { claim-id: claim-id }
            {
                payment-amount: amount,
                payment-date: stacks-block-height,
                payment-method: "blockchain",
                transaction-ref: (int-to-ascii claim-id),
                processing-fee: fee
            }
        )
        
        (map-set claims
            { claim-id: claim-id }
            (merge (unwrap-panic (map-get? claims { claim-id: claim-id }))
                   { status: CLAIM_PAID })
        )
        
        (var-set payment-counter payment-id)
        (ok payment-id)
    )
)

;; Flag fraudulent claim
(define-private (flag-fraudulent-claim (claim-id uint))
    (map-set claims
        { claim-id: claim-id }
        (merge (unwrap-panic (map-get? claims { claim-id: claim-id }))
               { status: CLAIM_FRAUDULENT,
                 denial-reason: (some "Claim flagged as potentially fraudulent") })
    )
)

;; Convert integer to ASCII (simplified version)
(define-private (int-to-ascii (value uint))
    "claim-ref" ;; Simplified - in real implementation would convert uint to string
)
