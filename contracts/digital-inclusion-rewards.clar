;; digital-inclusion-rewards
;; Token incentives for hotspot sponsors, network maintainers, and digital literacy volunteers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-insufficient-balance (err u402))
(define-constant err-invalid-amount (err u403))
(define-constant err-already-claimed (err u404))
(define-constant err-not-eligible (err u405))

;; Token constants
(define-constant token-name "WiFi-Inclusion")
(define-constant token-symbol "WIFI")
(define-constant token-decimals u6)
(define-constant initial-supply u1000000000000)

;; Reward rates (tokens per action)
(define-constant sponsor-reward-rate u1000)
(define-constant maintainer-reward-rate u500)
(define-constant volunteer-reward-rate u250)
(define-constant uptime-bonus-rate u100)

;; Data Variables
(define-data-var total-supply uint initial-supply)
(define-data-var total-distributed uint u0)
(define-data-var reward-pool-balance uint initial-supply)

;; Data Maps
(define-map token-balances
  principal
  uint
)

(define-map participant-profile
  principal
  {
    role: (string-ascii 20),
    total-earned: uint,
    total-claimed: uint,
    participation-start: uint,
    last-reward-claim: uint,
    contribution-score: uint
  }
)

(define-map sponsor-contributions
  { sponsor: principal, hotspot-id: uint }
  {
    contribution-type: (string-ascii 50),
    initial-investment: uint,
    monthly-cost: uint,
    start-date: uint,
    total-rewards-earned: uint,
    is-active: bool
  }
)

(define-map maintainer-activity
  { maintainer: principal, activity-id: uint }
  {
    hotspot-id: uint,
    activity-type: (string-ascii 50),
    timestamp: uint,
    reward-amount: uint,
    verified: bool
  }
)

(define-map volunteer-contributions
  { volunteer: principal, contribution-id: uint }
  {
    contribution-type: (string-ascii 100),
    hours-contributed: uint,
    impact-score: uint,
    timestamp: uint,
    reward-amount: uint
  }
)

(define-map pending-rewards
  principal
  uint
)

(define-map reward-distribution-log
  { recipient: principal, log-id: uint }
  {
    amount: uint,
    reason: (string-ascii 256),
    timestamp: uint,
    distribution-type: (string-ascii 50)
  }
)

(define-map uptime-bonuses
  { sponsor: principal, period: uint }
  {
    uptime-percentage: uint,
    bonus-amount: uint,
    calculated-at: uint
  }
)

;; Read-only functions
(define-read-only (get-balance (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (get-participant-profile (participant principal))
  (ok (map-get? participant-profile participant))
)

(define-read-only (get-pending-rewards (participant principal))
  (ok (default-to u0 (map-get? pending-rewards participant)))
)

(define-read-only (get-sponsor-contribution (sponsor principal) (hotspot-id uint))
  (ok (map-get? sponsor-contributions { sponsor: sponsor, hotspot-id: hotspot-id }))
)

(define-read-only (get-maintainer-activity (maintainer principal) (activity-id uint))
  (ok (map-get? maintainer-activity { maintainer: maintainer, activity-id: activity-id }))
)

(define-read-only (get-volunteer-contribution (volunteer principal) (contribution-id uint))
  (ok (map-get? volunteer-contributions { volunteer: volunteer, contribution-id: contribution-id }))
)

(define-read-only (get-reward-pool-balance)
  (ok (var-get reward-pool-balance))
)

(define-read-only (get-total-distributed)
  (ok (var-get total-distributed))
)

(define-read-only (calculate-sponsor-reward (months-active uint) (uptime uint))
  (let (
    (base-reward (* sponsor-reward-rate months-active))
    (uptime-bonus (if (>= uptime u95) (* uptime-bonus-rate months-active) u0))
  )
    (ok (+ base-reward uptime-bonus))
  )
)

;; Private functions
(define-private (add-to-balance (account principal) (amount uint))
  (let (
    (current-balance (default-to u0 (map-get? token-balances account)))
  )
    (map-set token-balances account (+ current-balance amount))
  )
)

(define-private (deduct-from-balance (account principal) (amount uint))
  (let (
    (current-balance (default-to u0 (map-get? token-balances account)))
  )
    (if (>= current-balance amount)
      (begin
        (map-set token-balances account (- current-balance amount))
        (ok true)
      )
      (err err-insufficient-balance)
    )
  )
)

(define-private (update-participant-earnings (participant principal) (amount uint))
  (match (map-get? participant-profile participant)
    profile (map-set participant-profile participant (merge profile {
      total-earned: (+ (get total-earned profile) amount)
    }))
    true
  )
)

;; Public functions
(define-public (register-participant (role (string-ascii 20)))
  (begin
    (map-set participant-profile tx-sender {
      role: role,
      total-earned: u0,
      total-claimed: u0,
      participation-start: stacks-block-height,
      last-reward-claim: stacks-block-height,
      contribution-score: u0
    })
    
    (ok true)
  )
)

(define-public (register-sponsor-contribution
  (hotspot-id uint)
  (contribution-type (string-ascii 50))
  (initial-investment uint)
  (monthly-cost uint)
)
  (begin
    (map-set sponsor-contributions
      { sponsor: tx-sender, hotspot-id: hotspot-id }
      {
        contribution-type: contribution-type,
        initial-investment: initial-investment,
        monthly-cost: monthly-cost,
        start-date: stacks-block-height,
        total-rewards-earned: u0,
        is-active: true
      }
    )
    
    (map-set pending-rewards tx-sender
      (+ (default-to u0 (map-get? pending-rewards tx-sender)) sponsor-reward-rate)
    )
    
    (ok true)
  )
)

(define-public (record-maintainer-activity
  (activity-id uint)
  (hotspot-id uint)
  (activity-type (string-ascii 50))
)
  (let (
    (reward-amount maintainer-reward-rate)
  )
    (map-set maintainer-activity
      { maintainer: tx-sender, activity-id: activity-id }
      {
        hotspot-id: hotspot-id,
        activity-type: activity-type,
        timestamp: stacks-block-height,
        reward-amount: reward-amount,
        verified: false
      }
    )
    
    (ok true)
  )
)

(define-public (verify-maintainer-activity (maintainer principal) (activity-id uint))
  (let (
    (activity (unwrap! (map-get? maintainer-activity { maintainer: maintainer, activity-id: activity-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set maintainer-activity
      { maintainer: maintainer, activity-id: activity-id }
      (merge activity { verified: true })
    )
    
    (map-set pending-rewards maintainer
      (+ (default-to u0 (map-get? pending-rewards maintainer)) (get reward-amount activity))
    )
    
    (ok true)
  )
)

(define-public (record-volunteer-contribution
  (contribution-id uint)
  (contribution-type (string-ascii 100))
  (hours-contributed uint)
  (impact-score uint)
)
  (let (
    (reward-multiplier (if (> impact-score u7) u2 u1))
    (reward-amount (* volunteer-reward-rate (* hours-contributed reward-multiplier)))
  )
    (asserts! (<= impact-score u10) err-invalid-amount)
    
    (map-set volunteer-contributions
      { volunteer: tx-sender, contribution-id: contribution-id }
      {
        contribution-type: contribution-type,
        hours-contributed: hours-contributed,
        impact-score: impact-score,
        timestamp: stacks-block-height,
        reward-amount: reward-amount
      }
    )
    
    (map-set pending-rewards tx-sender
      (+ (default-to u0 (map-get? pending-rewards tx-sender)) reward-amount)
    )
    
    (ok true)
  )
)

(define-public (claim-rewards)
  (let (
    (pending (default-to u0 (map-get? pending-rewards tx-sender)))
    (pool-balance (var-get reward-pool-balance))
  )
    (asserts! (> pending u0) err-not-eligible)
    (asserts! (>= pool-balance pending) err-insufficient-balance)
    
    (add-to-balance tx-sender pending)
    (map-delete pending-rewards tx-sender)
    
    (var-set reward-pool-balance (- pool-balance pending))
    (var-set total-distributed (+ (var-get total-distributed) pending))
    
    (update-participant-earnings tx-sender pending)
    
    (match (map-get? participant-profile tx-sender)
      profile (map-set participant-profile tx-sender (merge profile {
        total-claimed: (+ (get total-claimed profile) pending),
        last-reward-claim: stacks-block-height
      }))
      true
    )
    
    (ok pending)
  )
)

(define-public (distribute-uptime-bonus
  (sponsor principal)
  (hotspot-id uint)
  (period uint)
  (uptime-percentage uint)
)
  (let (
    (contribution (unwrap! (map-get? sponsor-contributions { sponsor: sponsor, hotspot-id: hotspot-id }) err-not-found))
    (bonus-amount (if (>= uptime-percentage u95) (* uptime-bonus-rate u1) u0))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= uptime-percentage u100) err-invalid-amount)
    (asserts! (get is-active contribution) err-not-eligible)
    
    (map-set uptime-bonuses
      { sponsor: sponsor, period: period }
      {
        uptime-percentage: uptime-percentage,
        bonus-amount: bonus-amount,
        calculated-at: stacks-block-height
      }
    )
    
    (if (> bonus-amount u0)
      (map-set pending-rewards sponsor
        (+ (default-to u0 (map-get? pending-rewards sponsor)) bonus-amount)
      )
      true
    )
    
    (ok true)
  )
)

(define-public (deactivate-sponsor-contribution (sponsor principal) (hotspot-id uint))
  (let (
    (contribution (unwrap! (map-get? sponsor-contributions { sponsor: sponsor, hotspot-id: hotspot-id }) err-not-found))
  )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender sponsor)) err-owner-only)
    
    (map-set sponsor-contributions
      { sponsor: sponsor, hotspot-id: hotspot-id }
      (merge contribution { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (update-contribution-score (participant principal) (new-score uint))
  (let (
    (profile (unwrap! (map-get? participant-profile participant) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-score u100) err-invalid-amount)
    
    (map-set participant-profile participant (merge profile {
      contribution-score: new-score
    }))
    
    (ok true)
  )
)

(define-public (transfer (amount uint) (recipient principal))
  (let (
    (sender-balance (default-to u0 (map-get? token-balances tx-sender)))
  )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    
    (unwrap! (deduct-from-balance tx-sender amount) err-insufficient-balance)
    (add-to-balance recipient amount)
    
    (ok true)
  )
)

;; title: digital-inclusion-rewards
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

