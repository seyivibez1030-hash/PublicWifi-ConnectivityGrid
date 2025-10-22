;; hotspot-infrastructure-registry
;; Map WiFi access points with signal strength, bandwidth capacity, and coverage areas

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))

;; Data Variables
(define-data-var hotspot-counter uint u0)
(define-data-var total-active-hotspots uint u0)

;; Data Maps
(define-map hotspots
  uint
  {
    owner: principal,
    location-lat: int,
    location-lon: int,
    coverage-radius: uint,
    signal-strength: uint,
    bandwidth-capacity: uint,
    equipment-type: (string-ascii 50),
    status: (string-ascii 20),
    registered-at: uint,
    last-updated: uint
  }
)

(define-map hotspot-by-owner
  principal
  (list 100 uint)
)

(define-map hotspot-status-log
  { hotspot-id: uint, log-index: uint }
  {
    status: (string-ascii 20),
    timestamp: uint,
    notes: (string-ascii 256)
  }
)

(define-map hotspot-metrics
  uint
  {
    uptime-percentage: uint,
    total-connections: uint,
    avg-signal-quality: uint,
    maintenance-count: uint
  }
)

;; Read-only functions
(define-read-only (get-hotspot (hotspot-id uint))
  (ok (map-get? hotspots hotspot-id))
)

(define-read-only (get-hotspot-count)
  (ok (var-get hotspot-counter))
)

(define-read-only (get-active-hotspot-count)
  (ok (var-get total-active-hotspots))
)

(define-read-only (get-owner-hotspots (owner principal))
  (ok (default-to (list) (map-get? hotspot-by-owner owner)))
)

(define-read-only (get-hotspot-metrics (hotspot-id uint))
  (ok (map-get? hotspot-metrics hotspot-id))
)

(define-read-only (get-hotspot-status-log (hotspot-id uint) (log-index uint))
  (ok (map-get? hotspot-status-log { hotspot-id: hotspot-id, log-index: log-index }))
)

(define-read-only (is-hotspot-active (hotspot-id uint))
  (match (map-get? hotspots hotspot-id)
    hotspot (ok (is-eq (get status hotspot) "active"))
    (err err-not-found)
  )
)

(define-read-only (get-coverage-area (hotspot-id uint))
  (match (map-get? hotspots hotspot-id)
    hotspot (ok {
      lat: (get location-lat hotspot),
      lon: (get location-lon hotspot),
      radius: (get coverage-radius hotspot)
    })
    (err err-not-found)
  )
)

;; Private functions
(define-private (add-hotspot-to-owner-list (owner principal) (hotspot-id uint))
  (let (
    (current-list (default-to (list) (map-get? hotspot-by-owner owner)))
  )
    (map-set hotspot-by-owner owner (unwrap-panic (as-max-len? (append current-list hotspot-id) u100)))
  )
)

(define-private (increment-active-count)
  (var-set total-active-hotspots (+ (var-get total-active-hotspots) u1))
)

(define-private (decrement-active-count)
  (var-set total-active-hotspots (- (var-get total-active-hotspots) u1))
)

;; Public functions
(define-public (register-hotspot
  (location-lat int)
  (location-lon int)
  (coverage-radius uint)
  (signal-strength uint)
  (bandwidth-capacity uint)
  (equipment-type (string-ascii 50))
)
  (let (
    (hotspot-id (+ (var-get hotspot-counter) u1))
    (current-block stacks-block-height)
  )
    (asserts! (and (> coverage-radius u0) (<= coverage-radius u10000)) err-invalid-input)
    (asserts! (and (>= signal-strength u0) (<= signal-strength u100)) err-invalid-input)
    (asserts! (> bandwidth-capacity u0) err-invalid-input)
    
    (map-set hotspots hotspot-id {
      owner: tx-sender,
      location-lat: location-lat,
      location-lon: location-lon,
      coverage-radius: coverage-radius,
      signal-strength: signal-strength,
      bandwidth-capacity: bandwidth-capacity,
      equipment-type: equipment-type,
      status: "pending",
      registered-at: current-block,
      last-updated: current-block
    })
    
    (map-set hotspot-metrics hotspot-id {
      uptime-percentage: u0,
      total-connections: u0,
      avg-signal-quality: signal-strength,
      maintenance-count: u0
    })
    
    (add-hotspot-to-owner-list tx-sender hotspot-id)
    (var-set hotspot-counter hotspot-id)
    
    (ok hotspot-id)
  )
)

(define-public (activate-hotspot (hotspot-id uint))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status hotspot) "pending") err-invalid-input)
    
    (map-set hotspots hotspot-id (merge hotspot {
      status: "active",
      last-updated: stacks-block-height
    }))
    
    (increment-active-count)
    (ok true)
  )
)

(define-public (update-hotspot-status (hotspot-id uint) (new-status (string-ascii 20)) (notes (string-ascii 256)))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
    (was-active (is-eq (get status hotspot) "active"))
    (is-becoming-active (is-eq new-status "active"))
  )
    (asserts! (is-eq tx-sender (get owner hotspot)) err-unauthorized)
    
    (map-set hotspots hotspot-id (merge hotspot {
      status: new-status,
      last-updated: stacks-block-height
    }))
    
    (if (and was-active (not is-becoming-active))
      (decrement-active-count)
      true
    )
    
    (if (and (not was-active) is-becoming-active)
      (increment-active-count)
      true
    )
    
    (ok true)
  )
)

(define-public (update-signal-strength (hotspot-id uint) (new-strength uint))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
  )
    (asserts! (is-eq tx-sender (get owner hotspot)) err-unauthorized)
    (asserts! (<= new-strength u100) err-invalid-input)
    
    (map-set hotspots hotspot-id (merge hotspot {
      signal-strength: new-strength,
      last-updated: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (update-bandwidth-capacity (hotspot-id uint) (new-capacity uint))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
  )
    (asserts! (is-eq tx-sender (get owner hotspot)) err-unauthorized)
    (asserts! (> new-capacity u0) err-invalid-input)
    
    (map-set hotspots hotspot-id (merge hotspot {
      bandwidth-capacity: new-capacity,
      last-updated: stacks-block-height
    }))
    
    (ok true)
  )
)

(define-public (record-connection (hotspot-id uint))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
    (metrics (unwrap! (map-get? hotspot-metrics hotspot-id) err-not-found))
  )
    (asserts! (is-eq (get status hotspot) "active") err-invalid-input)
    
    (map-set hotspot-metrics hotspot-id (merge metrics {
      total-connections: (+ (get total-connections metrics) u1)
    }))
    
    (ok true)
  )
)

(define-public (update-uptime (hotspot-id uint) (uptime-percentage uint))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
    (metrics (unwrap! (map-get? hotspot-metrics hotspot-id) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= uptime-percentage u100) err-invalid-input)
    
    (map-set hotspot-metrics hotspot-id (merge metrics {
      uptime-percentage: uptime-percentage
    }))
    
    (ok true)
  )
)

(define-public (record-maintenance (hotspot-id uint))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
    (metrics (unwrap! (map-get? hotspot-metrics hotspot-id) err-not-found))
  )
    (asserts! (is-eq tx-sender (get owner hotspot)) err-unauthorized)
    
    (map-set hotspot-metrics hotspot-id (merge metrics {
      maintenance-count: (+ (get maintenance-count metrics) u1)
    }))
    
    (ok true)
  )
)

(define-public (deactivate-hotspot (hotspot-id uint))
  (let (
    (hotspot (unwrap! (map-get? hotspots hotspot-id) err-not-found))
  )
    (asserts! (is-eq tx-sender (get owner hotspot)) err-unauthorized)
    (asserts! (is-eq (get status hotspot) "active") err-invalid-input)
    
    (map-set hotspots hotspot-id (merge hotspot {
      status: "inactive",
      last-updated: stacks-block-height
    }))
    
    (decrement-active-count)
    (ok true)
  )
)

;; title: hotspot-infrastructure-registry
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

