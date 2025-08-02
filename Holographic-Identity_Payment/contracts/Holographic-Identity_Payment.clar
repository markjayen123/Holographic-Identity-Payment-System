;; Holographic Identity Payment System
;; A secure payment system with holographic identity verification
;; Written in Clarity for Stacks blockchain

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-identity (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-identity-exists (err u104))
(define-constant err-payment-failed (err u105))
(define-constant err-invalid-hologram (err u106))
(define-constant err-contract-inactive (err u107))
(define-constant err-low-reputation (err u108))
(define-constant err-invalid-amount (err u109))

;; Data Variables
(define-data-var contract-active bool true)
(define-data-var min-payment-amount uint u1000000) ;; 1 STX in microSTX
(define-data-var total-transactions uint u0)
(define-data-var identity-counter uint u0)
(define-data-var system-fee-rate uint u100) ;; 1% fee (100 basis points)
(define-data-var current-timestamp uint u0) ;; Custom timestamp counter

;; Identity Structure
(define-map holographic-identities
  { user: principal }
  {
    identity-id: uint,
    hologram-hash: (buff 32),
    biometric-hash: (buff 32),
    verification-level: uint,
    created-at: uint,
    last-verified: uint,
    is-active: bool,
    reputation-score: uint,
    failed-attempts: uint
  }
)

;; Payment Records
(define-map payment-records
  { transaction-id: uint }
  {
    sender: principal,
    recipient: principal,
    amount: uint,
    fee: uint,
    timestamp: uint,
    hologram-verified: bool,
    payment-hash: (buff 32),
    status: (string-ascii 20)
  }
)

;; User Balances
(define-map user-balances
  { user: principal }
  { 
    balance: uint,
    locked-balance: uint,
    total-sent: uint,
    total-received: uint
  }
)

;; Hologram Verification Patterns
(define-map verification-patterns
  { pattern-id: uint }
  {
    pattern-hash: (buff 32),
    complexity-level: uint,
    is-active: bool,
    usage-count: uint
  }
)

;; Authorization Map
(define-map authorized-verifiers
  { verifier: principal }
  { 
    authorized: bool,
    verification-count: uint,
    added-at: uint
  }
)

;; Security tracking
(define-map user-security-log
  { user: principal }
  { 
    last-login: uint,
    failed-login-attempts: uint,
    is-locked: bool,
    lock-until: uint
  }
)

;; Read-only functions

(define-read-only (get-identity (user principal))
  (map-get? holographic-identities { user: user })
)

(define-read-only (get-payment-record (tx-id uint))
  (map-get? payment-records { transaction-id: tx-id })
)

(define-read-only (get-user-balance (user principal))
  (default-to u0 (get balance (map-get? user-balances { user: user })))
)

(define-read-only (get-user-locked-balance (user principal))
  (default-to u0 (get locked-balance (map-get? user-balances { user: user })))
)

(define-read-only (get-contract-status)
  {
    active: (var-get contract-active),
    total-identities: (var-get identity-counter),
    total-transactions: (var-get total-transactions),
    min-payment: (var-get min-payment-amount),
    fee-rate: (var-get system-fee-rate)
  }
)

(define-read-only (is-identity-verified (user principal))
  (match (map-get? holographic-identities { user: user })
    identity-data (and 
      (get is-active identity-data)
      (>= (get verification-level identity-data) u3)
      (< (get failed-attempts identity-data) u5)
    )
    false
  )
)

(define-read-only (get-reputation-score (user principal))
  (match (map-get? holographic-identities { user: user })
    identity-data (get reputation-score identity-data)
    u0
  )
)

(define-read-only (verify-hologram-pattern (user principal) (pattern-hash (buff 32)))
  (match (map-get? holographic-identities { user: user })
    identity-data (is-eq (get hologram-hash identity-data) pattern-hash)
    false
  )
)

(define-read-only (get-current-timestamp)
  (var-get current-timestamp)
)

(define-read-only (calculate-fee (amount uint))
  (/ (* amount (var-get system-fee-rate)) u10000)
)

(define-read-only (get-user-stats (user principal))
  (match (map-get? user-balances { user: user })
    balance-data {
      balance: (get balance balance-data),
      locked-balance: (get locked-balance balance-data),
      total-sent: (get total-sent balance-data),
      total-received: (get total-received balance-data),
      reputation: (get-reputation-score user),
      verified: (is-identity-verified user)
    }
    {
      balance: u0,
      locked-balance: u0,
      total-sent: u0,
      total-received: u0,
      reputation: u0,
      verified: false
    }
  )
)

;; Private functions

(define-private (is-authorized (user principal))
  (or 
    (is-eq user contract-owner)
    (default-to false (get authorized (map-get? authorized-verifiers { verifier: user })))
  )
)

(define-private (increment-timestamp)
  (let ((current-time (var-get current-timestamp)))
    (var-set current-timestamp (+ current-time u1))
    (+ current-time u1)
  )
)

(define-private (generate-payment-hash (sender principal) (recipient principal) (amount uint) (timestamp uint))
  (keccak256 (concat
    (concat 
      (concat (unwrap-panic (to-consensus-buff? sender)) (unwrap-panic (to-consensus-buff? recipient)))
      (unwrap-panic (to-consensus-buff? amount))
    )
    (unwrap-panic (to-consensus-buff? timestamp))
  ))
)

(define-private (update-reputation (user principal) (score-change int))
  (match (map-get? holographic-identities { user: user })
    identity-data
    (let ((current-score (get reputation-score identity-data))
          (new-score (if (> score-change 0)
                       (+ current-score (to-uint score-change))
                       (if (> current-score (to-uint (* score-change -1)))
                         (- current-score (to-uint (* score-change -1)))
                         u0))))
      (map-set holographic-identities
        { user: user }
        (merge identity-data { reputation-score: new-score })
      )
      (ok new-score)
    )
    err-invalid-identity
  )
)

(define-private (generate-identity-id)
  (let ((current-id (var-get identity-counter)))
    (var-set identity-counter (+ current-id u1))
    (+ current-id u1)
  )
)

(define-private (is-user-locked (user principal))
  (match (map-get? user-security-log { user: user })
    security-data (and 
      (get is-locked security-data)
      (> (get lock-until security-data) (var-get current-timestamp))
    )
    false
  )
)

(define-private (lock-user-account (user principal) (duration uint))
  (let ((current-time (var-get current-timestamp)))
    (map-set user-security-log
      { user: user }
      {
        last-login: current-time,
        failed-login-attempts: u0,
        is-locked: true,
        lock-until: (+ current-time duration)
      }
    )
  )
)

;; Public functions

(define-public (register-holographic-identity 
  (hologram-hash (buff 32)) 
  (biometric-hash (buff 32)))
  (let ((user tx-sender)
        (identity-id (generate-identity-id))
        (creation-time (increment-timestamp)))
    (asserts! (var-get contract-active) err-contract-inactive)
    (asserts! (is-none (map-get? holographic-identities { user: user })) err-identity-exists)
    (asserts! (not (is-user-locked user)) err-not-authorized)
    
    (map-set holographic-identities
      { user: user }
      {
        identity-id: identity-id,
        hologram-hash: hologram-hash,
        biometric-hash: biometric-hash,
        verification-level: u1,
        created-at: creation-time,
        last-verified: creation-time,
        is-active: true,
        reputation-score: u100,
        failed-attempts: u0
      }
    )
    
    ;; Initialize user balance
    (map-set user-balances 
      { user: user } 
      { 
        balance: u0,
        locked-balance: u0,
        total-sent: u0,
        total-received: u0
      }
    )
    
    ;; Initialize security log
    (map-set user-security-log
      { user: user }
      {
        last-login: creation-time,
        failed-login-attempts: u0,
        is-locked: false,
        lock-until: u0
      }
    )
    
    (print { event: "identity-registered", user: user, identity-id: identity-id })
    (ok identity-id)
  )
)

(define-public (verify-identity (user principal) (hologram-hash (buff 32)) (biometric-hash (buff 32)))
  (let ((verification-time (increment-timestamp)))
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (asserts! (var-get contract-active) err-contract-inactive)
    (asserts! (not (is-user-locked user)) err-not-authorized)
    
    (match (map-get? holographic-identities { user: user })
      identity-data
      (if (and 
            (is-eq (get hologram-hash identity-data) hologram-hash)
            (is-eq (get biometric-hash identity-data) biometric-hash))
        (begin
          (map-set holographic-identities
            { user: user }
            (merge identity-data 
              { 
                verification-level: (if (< (+ (get verification-level identity-data) u1) u10)
                                   (+ (get verification-level identity-data) u1)
                                   u10),
                last-verified: verification-time,
                failed-attempts: u0
              }
            )
          )
          ;; Update verifier count
          (match (map-get? authorized-verifiers { verifier: tx-sender })
            verifier-data
            (map-set authorized-verifiers
              { verifier: tx-sender }
              (merge verifier-data 
                { verification-count: (+ (get verification-count verifier-data) u1) }
              )
            )
            false
          )
          (print { event: "identity-verified", user: user, verifier: tx-sender })
          (ok true)
        )
        (begin
          ;; Increment failed attempts
          (map-set holographic-identities
            { user: user }
            (merge identity-data 
              { failed-attempts: (+ (get failed-attempts identity-data) u1) }
            )
          )
          ;; Lock account if too many failed attempts
          (if (>= (+ (get failed-attempts identity-data) u1) u5)
            (lock-user-account user u144) ;; Lock for 144 time units
            false
          )
          err-invalid-hologram
        )
      )
      err-invalid-identity
    )
  )
)

(define-public (deposit-funds (amount uint))
  (let ((user tx-sender))
    (asserts! (var-get contract-active) err-contract-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (is-identity-verified user) err-invalid-identity)
    (asserts! (not (is-user-locked user)) err-not-authorized)
    
    (match (map-get? user-balances { user: user })
      balance-data
      (begin
        (map-set user-balances 
          { user: user } 
          (merge balance-data 
            { balance: (+ (get balance balance-data) amount) }
          )
        )
        (print { event: "funds-deposited", user: user, amount: amount })
        (ok (+ (get balance balance-data) amount))
      )
      ;; Initialize if no balance record exists
      (begin
        (map-set user-balances 
          { user: user } 
          { 
            balance: amount,
            locked-balance: u0,
            total-sent: u0,
            total-received: u0
          }
        )
        (print { event: "funds-deposited", user: user, amount: amount })
        (ok amount)
      )
    )
  )
)

(define-public (holographic-payment 
  (recipient principal) 
  (amount uint) 
  (hologram-verification (buff 32)))
  (let ((sender tx-sender)
        (tx-id (+ (var-get total-transactions) u1))
        (fee (calculate-fee amount))
        (total-amount (+ amount fee)))
    
    (asserts! (var-get contract-active) err-contract-inactive)
    (asserts! (>= amount (var-get min-payment-amount)) err-invalid-amount)
    (asserts! (is-identity-verified sender) err-invalid-identity)
    (asserts! (is-identity-verified recipient) err-invalid-identity)
    (asserts! (verify-hologram-pattern sender hologram-verification) err-invalid-hologram)
    (asserts! (not (is-user-locked sender)) err-not-authorized)
    (asserts! (not (is-user-locked recipient)) err-not-authorized)
    
    (match (map-get? user-balances { user: sender })
      sender-balance
      (begin
        (asserts! (>= (get balance sender-balance) total-amount) err-insufficient-funds)
        
        ;; Update sender balance
        (map-set user-balances 
          { user: sender } 
          (merge sender-balance {
            balance: (- (get balance sender-balance) total-amount),
            total-sent: (+ (get total-sent sender-balance) amount)
          })
        )
        
        ;; Update recipient balance
        (match (map-get? user-balances { user: recipient })
          recipient-balance
          (map-set user-balances 
            { user: recipient } 
            (merge recipient-balance {
              balance: (+ (get balance recipient-balance) amount),
              total-received: (+ (get total-received recipient-balance) amount)
            })
          )
          ;; Initialize recipient balance if doesn't exist
          (map-set user-balances 
            { user: recipient } 
            { 
              balance: amount,
              locked-balance: u0,
              total-sent: u0,
              total-received: amount
            }
          )
        )
        
        ;; Record the payment
        (let ((payment-hash (generate-payment-hash sender recipient amount (var-get current-timestamp))))
          (map-set payment-records
            { transaction-id: tx-id }
            {
              sender: sender,
              recipient: recipient,
              amount: amount,
              fee: fee,
              timestamp: (var-get current-timestamp),
              hologram-verified: true,
              payment-hash: payment-hash,
              status: "completed"
            }
          )
        )
        
        ;; Update reputation scores
        (unwrap-panic (update-reputation sender 5))
        (unwrap-panic (update-reputation recipient 3))
        
        ;; Update transaction counter
        (var-set total-transactions tx-id)
        
        (print { 
          event: "payment-completed", 
          tx-id: tx-id, 
          sender: sender, 
          recipient: recipient, 
          amount: amount,
          fee: fee
        })
        (ok tx-id)
      )
      err-invalid-identity
    )
  )
)

(define-public (emergency-payment (recipient principal) (amount uint))
  (let ((sender tx-sender)
        (tx-id (+ (var-get total-transactions) u1))
        (fee (calculate-fee amount))
        (total-amount (+ amount fee)))
    
    (asserts! (var-get contract-active) err-contract-inactive)
    (asserts! (>= (get-reputation-score sender) u500) err-low-reputation)
    (asserts! (not (is-user-locked sender)) err-not-authorized)
    (asserts! (> amount u0) err-invalid-amount)
    
    (match (map-get? user-balances { user: sender })
      sender-balance
      (begin
        (asserts! (>= (get balance sender-balance) total-amount) err-insufficient-funds)
        
        ;; Process payment without hologram verification
        (map-set user-balances 
          { user: sender } 
          (merge sender-balance {
            balance: (- (get balance sender-balance) total-amount),
            total-sent: (+ (get total-sent sender-balance) amount)
          })
        )
        
        (match (map-get? user-balances { user: recipient })
          recipient-balance
          (map-set user-balances 
            { user: recipient } 
            (merge recipient-balance {
              balance: (+ (get balance recipient-balance) amount),
              total-received: (+ (get total-received recipient-balance) amount)
            })
          )
          (map-set user-balances 
            { user: recipient } 
            { 
              balance: amount,
              locked-balance: u0,
              total-sent: u0,
              total-received: amount
            }
          )
        )
        
        ;; Record emergency payment
        (let ((payment-hash (generate-payment-hash sender recipient amount (var-get current-timestamp))))
          (map-set payment-records
            { transaction-id: tx-id }
            {
              sender: sender,
              recipient: recipient,
              amount: amount,
              fee: fee,
              timestamp: (var-get current-timestamp),
              hologram-verified: false,
              payment-hash: payment-hash,
              status: "emergency"
            }
          )
        )
        
        ;; Reduce reputation for emergency use
        (unwrap-panic (update-reputation sender -10))
        (var-set total-transactions tx-id)
        
        (print { 
          event: "emergency-payment", 
          tx-id: tx-id, 
          sender: sender, 
          recipient: recipient, 
          amount: amount 
        })
        (ok tx-id)
      )
      err-invalid-identity
    )
  )
)

(define-public (withdraw-funds (amount uint))
  (let ((user tx-sender))
    (asserts! (var-get contract-active) err-contract-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (is-identity-verified user) err-invalid-identity)
    (asserts! (not (is-user-locked user)) err-not-authorized)
    
    (match (map-get? user-balances { user: user })
      balance-data
      (begin
        (asserts! (>= (get balance balance-data) amount) err-insufficient-funds)
        (map-set user-balances 
          { user: user } 
          (merge balance-data 
            { balance: (- (get balance balance-data) amount) }
          )
        )
        (print { event: "funds-withdrawn", user: user, amount: amount })
        (ok (- (get balance balance-data) amount))
      )
      err-invalid-identity
    )
  )
)

;; Admin functions

(define-public (add-authorized-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-verifiers 
      { verifier: verifier } 
      { 
        authorized: true,
        verification-count: u0,
        added-at: (increment-timestamp)
      }
    )
    (print { event: "verifier-added", verifier: verifier })
    (ok true)
  )
)

(define-public (remove-authorized-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-verifiers 
      { verifier: verifier } 
      { 
        authorized: false,
        verification-count: u0,
        added-at: (increment-timestamp)
      }
    )
    (print { event: "verifier-removed", verifier: verifier })
    (ok true)
  )
)

(define-public (set-contract-active (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-active active)
    (print { event: "contract-status-changed", active: active })
    (ok active)
  )
)

(define-public (set-min-payment-amount (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-amount)
    (var-set min-payment-amount amount)
    (print { event: "min-payment-updated", amount: amount })
    (ok amount)
  )
)

(define-public (set-system-fee-rate (rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= rate u1000) err-invalid-amount) ;; Max 10% fee
    (var-set system-fee-rate rate)
    (print { event: "fee-rate-updated", rate: rate })
    (ok rate)
  )
)

(define-public (deactivate-identity (user principal))
  (begin
    (asserts! (is-authorized tx-sender) err-not-authorized)
    
    (match (map-get? holographic-identities { user: user })
      identity-data
      (begin
        (map-set holographic-identities
          { user: user }
          (merge identity-data { is-active: false })
        )
        (print { event: "identity-deactivated", user: user, by: tx-sender })
        (ok true)
      )
      err-invalid-identity
    )
  )
)

(define-public (unlock-user-account (user principal))
  (let ((current-time (increment-timestamp)))
    (asserts! (is-authorized tx-sender) err-not-authorized)
    (map-set user-security-log
      { user: user }
      {
        last-login: current-time,
        failed-login-attempts: u0,
        is-locked: false,
        lock-until: u0
      }
    )
    (print { event: "account-unlocked", user: user, by: tx-sender })
    (ok true)
  )
)

;; Initialize contract
(begin
  (map-set authorized-verifiers 
    { verifier: contract-owner } 
    { 
      authorized: true,
      verification-count: u0,
      added-at: u1
    }
  )
  (var-set current-timestamp u1) ;; Start timestamp at 1
  (print "Holographic Identity Payment System initialized")
)