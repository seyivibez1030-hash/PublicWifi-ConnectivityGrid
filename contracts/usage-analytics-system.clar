;; usage-analytics-system
;; Monitor bandwidth allocation, identify connectivity gaps, and optimize network expansion

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-invalid-input (err u303))

;; Data Variables
(define-data-var total-bandwidth-consumed uint u0)
(define-data-var total-sessions uint u0)
(define-data-var analytics-report-counter uint u0)

;; Data Maps
(define-map bandwidth-usage
  { hotspot-id: uint, time-period: uint }
  {
    total-bandwidth: uint,
    peak-bandwidth: uint,
    average-bandwidth: uint,
    active-connections: uint,
    data-uploaded: uint,
    data-downloaded: uint
  }
)

(define-map connection-sessions
  { hotspot-id: uint, session-id: uint }
  {
    user-identifier: (string-ascii 100),
    start-time: uint,
    end-time: (optional uint),
    bandwidth-used: uint,
    connection-quality: uint,
    session-duration: (optional uint)
  }
)

(define-map coverage-gaps
  uint
  {
    location-lat: int,
    location-lon: int,
    estimated-demand: uint,
    priority-level: uint,
    reported-at: uint,
    reported-by: principal,
    status: (string-ascii 20)
  }
)

(define-map hotspot-analytics
  uint
  {
    total-sessions: uint,
    total-bandwidth: uint,
    average-session-duration: uint,
    peak-usage-time: (optional uint),
    utilization-rate: uint,
    quality-score: uint
  }
)

(define-map time-based-metrics
  { hotspot-id: uint, hour: uint }
  {
    connection-count: uint,
    bandwidth-used: uint,
    average-quality: uint
  }
)

(define-map expansion-recommendations
  uint
  {
    target-location-lat: int,
    target-location-lon: int,
    estimated-coverage-radius: uint,
    expected-users: uint,
    priority-score: uint,
    justification: (string-ascii 256),
    created-at: uint,
    approved: bool
  }
)

;; Read-only functions
(define-read-only (get-bandwidth-usage (hotspot-id uint) (time-period uint))
  (ok (map-get? bandwidth-usage { hotspot-id: hotspot-id, time-period: time-period }))
)

(define-read-only (get-connection-session (hotspot-id uint) (session-id uint))
  (ok (map-get? connection-sessions { hotspot-id: hotspot-id, session-id: session-id }))
)

(define-read-only (get-coverage-gap (gap-id uint))
  (ok (map-get? coverage-gaps gap-id))
)

(define-read-only (get-hotspot-analytics (hotspot-id uint))
  (ok (map-get? hotspot-analytics hotspot-id))
)

(define-read-only (get-time-metrics (hotspot-id uint) (hour uint))
  (ok (map-get? time-based-metrics { hotspot-id: hotspot-id, hour: hour }))
)

(define-read-only (get-expansion-recommendation (rec-id uint))
  (ok (map-get? expansion-recommendations rec-id))
)

(define-read-only (get-total-bandwidth)
  (ok (var-get total-bandwidth-consumed))
)

(define-read-only (get-total-sessions)
  (ok (var-get total-sessions))
)

(define-read-only (calculate-utilization (hotspot-id uint))
  (match (map-get? hotspot-analytics hotspot-id)
    analytics (ok (get utilization-rate analytics))
    (err err-not-found)
  )
)

;; Private functions
(define-private (calculate-quality-score (connection-count uint) (avg-bandwidth uint))
  (let (
    (base-score (if (> connection-count u0) (if (<= (/ (* connection-count u10) u1) u100) (/ (* connection-count u10) u1) u100) u0))
    (bandwidth-factor (if (> avg-bandwidth u1000) u20 (/ avg-bandwidth u50)))
    (total-score (+ base-score bandwidth-factor))
  )
    (if (<= total-score u100) total-score u100)
  )
)

(define-private (determine-priority (demand uint) (existing-coverage uint))
  (if (> demand (* existing-coverage u2))
    u10
    (if (> demand existing-coverage)
      u7
      u5
    )
  )
)

;; Public functions
(define-public (record-bandwidth-usage
  (hotspot-id uint)
  (time-period uint)
  (total-bandwidth uint)
  (peak-bandwidth uint)
  (active-connections uint)
  (data-uploaded uint)
  (data-downloaded uint)
)
  (let (
    (average-bandwidth (if (> active-connections u0) (/ total-bandwidth active-connections) u0))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set bandwidth-usage
      { hotspot-id: hotspot-id, time-period: time-period }
      {
        total-bandwidth: total-bandwidth,
        peak-bandwidth: peak-bandwidth,
        average-bandwidth: average-bandwidth,
        active-connections: active-connections,
        data-uploaded: data-uploaded,
        data-downloaded: data-downloaded
      }
    )
    
    (var-set total-bandwidth-consumed (+ (var-get total-bandwidth-consumed) total-bandwidth))
    (ok true)
  )
)

(define-public (start-session
  (hotspot-id uint)
  (session-id uint)
  (user-identifier (string-ascii 100))
  (connection-quality uint)
)
  (begin
    (asserts! (<= connection-quality u100) err-invalid-input)
    
    (map-set connection-sessions
      { hotspot-id: hotspot-id, session-id: session-id }
      {
        user-identifier: user-identifier,
        start-time: stacks-block-height,
        end-time: none,
        bandwidth-used: u0,
        connection-quality: connection-quality,
        session-duration: none
      }
    )
    
    (var-set total-sessions (+ (var-get total-sessions) u1))
    (ok true)
  )
)

(define-public (end-session
  (hotspot-id uint)
  (session-id uint)
  (bandwidth-used uint)
)
  (let (
    (session (unwrap! (map-get? connection-sessions { hotspot-id: hotspot-id, session-id: session-id }) err-not-found))
    (duration (- stacks-block-height (get start-time session)))
  )
    (map-set connection-sessions
      { hotspot-id: hotspot-id, session-id: session-id }
      (merge session {
        end-time: (some stacks-block-height),
        bandwidth-used: bandwidth-used,
        session-duration: (some duration)
      })
    )
    
    (ok true)
  )
)

(define-public (report-coverage-gap
  (location-lat int)
  (location-lon int)
  (estimated-demand uint)
)
  (let (
    (gap-id (+ (var-get analytics-report-counter) u1))
    (priority (determine-priority estimated-demand u0))
  )
    (map-set coverage-gaps gap-id {
      location-lat: location-lat,
      location-lon: location-lon,
      estimated-demand: estimated-demand,
      priority-level: priority,
      reported-at: stacks-block-height,
      reported-by: tx-sender,
      status: "pending"
    })
    
    (var-set analytics-report-counter gap-id)
    (ok gap-id)
  )
)

(define-public (update-coverage-gap-status (gap-id uint) (new-status (string-ascii 20)))
  (let (
    (gap (unwrap! (map-get? coverage-gaps gap-id) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set coverage-gaps gap-id (merge gap {
      status: new-status
    }))
    
    (ok true)
  )
)

(define-public (update-hotspot-analytics
  (hotspot-id uint)
  (session-count uint)
  (total-bandwidth uint)
  (average-session-duration uint)
  (utilization-rate uint)
)
  (let (
    (quality (calculate-quality-score session-count total-bandwidth))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= utilization-rate u100) err-invalid-input)
    
    (map-set hotspot-analytics hotspot-id {
      total-sessions: session-count,
      total-bandwidth: total-bandwidth,
      average-session-duration: average-session-duration,
      peak-usage-time: none,
      utilization-rate: utilization-rate,
      quality-score: quality
    })
    
    (ok true)
  )
)

(define-public (record-time-metric
  (hotspot-id uint)
  (hour uint)
  (connection-count uint)
  (bandwidth-used uint)
  (average-quality uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< hour u24) err-invalid-input)
    (asserts! (<= average-quality u100) err-invalid-input)
    
    (map-set time-based-metrics
      { hotspot-id: hotspot-id, hour: hour }
      {
        connection-count: connection-count,
        bandwidth-used: bandwidth-used,
        average-quality: average-quality
      }
    )
    
    (ok true)
  )
)

(define-public (create-expansion-recommendation
  (target-lat int)
  (target-lon int)
  (coverage-radius uint)
  (expected-users uint)
  (justification (string-ascii 256))
)
  (let (
    (rec-id (+ (var-get analytics-report-counter) u1))
    (priority (determine-priority expected-users u10))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> coverage-radius u0) err-invalid-input)
    
    (map-set expansion-recommendations rec-id {
      target-location-lat: target-lat,
      target-location-lon: target-lon,
      estimated-coverage-radius: coverage-radius,
      expected-users: expected-users,
      priority-score: priority,
      justification: justification,
      created-at: stacks-block-height,
      approved: false
    })
    
    (var-set analytics-report-counter rec-id)
    (ok rec-id)
  )
)

(define-public (approve-expansion-recommendation (rec-id uint))
  (let (
    (recommendation (unwrap! (map-get? expansion-recommendations rec-id) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set expansion-recommendations rec-id (merge recommendation {
      approved: true
    }))
    
    (ok true)
  )
)

(define-public (update-peak-usage-time (hotspot-id uint) (peak-time uint))
  (let (
    (analytics (unwrap! (map-get? hotspot-analytics hotspot-id) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set hotspot-analytics hotspot-id (merge analytics {
      peak-usage-time: (some peak-time)
    }))
    
    (ok true)
  )
)

;; title: usage-analytics-system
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

