;; title: wiki-decay-rate-calculator
;; version: 1.0.0
;; summary: Measures the half-life of README accuracy in Planck time units
;; description: Tracks documentation decay rates and provides accuracy measurements

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-value (err u103))
(define-constant err-unauthorized (err u104))

;; Planck time unit (10^-44 seconds) - represented as base unit
(define-constant planck-time-unit u1)

;; Decay thresholds
(define-constant critical-decay-threshold u75)
(define-constant warning-decay-threshold u50)
(define-constant stable-decay-threshold u25)

;; Data Variables
(define-data-var total-documents uint u0)
(define-data-var total-observations uint u0)
(define-data-var system-enabled bool true)

;; Data Maps
(define-map documentation-entries
  { doc-id: (string-ascii 256) }
  {
    creator: principal,
    created-at: uint,
    last-updated: uint,
    observation-count: uint,
    accuracy-score: uint,
    decay-rate: uint,
    is-active: bool
  }
)

(define-map decay-history
  { doc-id: (string-ascii 256), observation-id: uint }
  {
    observed-at: uint,
    accuracy-at-observation: uint,
    observer: principal,
    notes: (string-ascii 512)
  }
)

(define-map observer-stats
  { observer: principal }
  {
    total-observations: uint,
    documents-tracked: uint,
    last-observation: uint
  }
)

;; Private Functions

(define-private (calculate-decay-rate (time-elapsed uint) (accuracy uint))
  (let
    (
      (base-decay (/ time-elapsed u100))
      (accuracy-factor (/ (- u100 accuracy) u10))
    )
    (+ base-decay accuracy-factor)
  )
)

(define-private (get-time-elapsed (start-time uint) (end-time uint))
  (if (>= end-time start-time)
    (- end-time start-time)
    u0
  )
)

(define-private (calculate-accuracy-score (decay-rate uint))
  (if (<= decay-rate u100)
    (- u100 decay-rate)
    u0
  )
)

(define-private (is-critically-decayed (decay-rate uint))
  (>= decay-rate critical-decay-threshold)
)

(define-private (requires-warning (decay-rate uint))
  (and 
    (>= decay-rate warning-decay-threshold)
    (< decay-rate critical-decay-threshold)
  )
)

;; Read-only Functions

(define-read-only (get-documentation-entry (doc-id (string-ascii 256)))
  (ok (map-get? documentation-entries { doc-id: doc-id }))
)

(define-read-only (get-decay-history (doc-id (string-ascii 256)) (observation-id uint))
  (ok (map-get? decay-history { doc-id: doc-id, observation-id: observation-id }))
)

(define-read-only (get-observer-stats (observer principal))
  (ok (map-get? observer-stats { observer: observer }))
)

(define-read-only (get-total-documents)
  (ok (var-get total-documents))
)

(define-read-only (get-total-observations)
  (ok (var-get total-observations))
)

(define-read-only (is-system-enabled)
  (ok (var-get system-enabled))
)

(define-read-only (get-decay-status (doc-id (string-ascii 256)))
  (let
    (
      (doc-entry (unwrap! (map-get? documentation-entries { doc-id: doc-id }) err-not-found))
      (decay-rate (get decay-rate doc-entry))
    )
    (ok {
      decay-rate: decay-rate,
      is-critical: (is-critically-decayed decay-rate),
      needs-warning: (requires-warning decay-rate),
      accuracy-score: (get accuracy-score doc-entry)
    })
  )
)

;; Public Functions

(define-public (register-documentation (doc-id (string-ascii 256)) (initial-accuracy uint))
  (let
    (
      (existing-doc (map-get? documentation-entries { doc-id: doc-id }))
    )
    (asserts! (var-get system-enabled) err-unauthorized)
    (asserts! (is-none existing-doc) err-already-exists)
    (asserts! (<= initial-accuracy u100) err-invalid-value)
    
    (map-set documentation-entries
      { doc-id: doc-id }
      {
        creator: tx-sender,
        created-at: stacks-block-height,
        last-updated: stacks-block-height,
        observation-count: u0,
        accuracy-score: initial-accuracy,
        decay-rate: u0,
        is-active: true
      }
    )
    
    (var-set total-documents (+ (var-get total-documents) u1))
    (ok true)
  )
)

(define-public (observe-documentation (doc-id (string-ascii 256)) (current-accuracy uint) (notes (string-ascii 512)))
  (let
    (
      (doc-entry (unwrap! (map-get? documentation-entries { doc-id: doc-id }) err-not-found))
      (time-elapsed (get-time-elapsed (get last-updated doc-entry) stacks-block-height))
      (new-decay-rate (calculate-decay-rate time-elapsed current-accuracy))
      (observation-id (get observation-count doc-entry))
      (observer-data (default-to 
        { total-observations: u0, documents-tracked: u0, last-observation: u0 }
        (map-get? observer-stats { observer: tx-sender })
      ))
    )
    (asserts! (var-get system-enabled) err-unauthorized)
    (asserts! (<= current-accuracy u100) err-invalid-value)
    (asserts! (get is-active doc-entry) err-unauthorized)
    
    ;; Update documentation entry
    (map-set documentation-entries
      { doc-id: doc-id }
      (merge doc-entry {
        last-updated: stacks-block-height,
        observation-count: (+ observation-id u1),
        accuracy-score: current-accuracy,
        decay-rate: new-decay-rate
      })
    )
    
    ;; Record observation history
    (map-set decay-history
      { doc-id: doc-id, observation-id: observation-id }
      {
        observed-at: stacks-block-height,
        accuracy-at-observation: current-accuracy,
        observer: tx-sender,
        notes: notes
      }
    )
    
    ;; Update observer stats
    (map-set observer-stats
      { observer: tx-sender }
      {
        total-observations: (+ (get total-observations observer-data) u1),
        documents-tracked: (+ (get documents-tracked observer-data) u1),
        last-observation: stacks-block-height
      }
    )
    
    (var-set total-observations (+ (var-get total-observations) u1))
    (ok new-decay-rate)
  )
)

(define-public (deactivate-documentation (doc-id (string-ascii 256)))
  (let
    (
      (doc-entry (unwrap! (map-get? documentation-entries { doc-id: doc-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator doc-entry)) err-owner-only)
    (asserts! (get is-active doc-entry) err-invalid-value)
    
    (map-set documentation-entries
      { doc-id: doc-id }
      (merge doc-entry { is-active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-documentation (doc-id (string-ascii 256)))
  (let
    (
      (doc-entry (unwrap! (map-get? documentation-entries { doc-id: doc-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator doc-entry)) err-owner-only)
    (asserts! (not (get is-active doc-entry)) err-invalid-value)
    
    (map-set documentation-entries
      { doc-id: doc-id }
      (merge doc-entry { 
        is-active: true,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (toggle-system (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set system-enabled enabled)
    (ok true)
  )
)

