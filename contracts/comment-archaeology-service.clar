;; title: comment-archaeology-service
;; version: 1.0.0
;; summary: Carbon dates inline documentation to warn of prehistoric assumptions
;; description: Provides archaeological analysis of code comments and tracks their age

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-unauthorized (err u204))

;; Time unit constants (in blocks)
(define-constant blocks-per-day u144)
(define-constant blocks-per-week u1008)
(define-constant blocks-per-month u4320)
(define-constant blocks-per-year u52560)

;; Age thresholds
(define-constant ancient-threshold u15768) ;; ~3 months
(define-constant prehistoric-threshold u52560) ;; ~1 year
(define-constant fossil-threshold u157680) ;; ~3 years

;; Data Variables
(define-data-var total-comments uint u0)
(define-data-var total-excavations uint u0)
(define-data-var service-active bool true)

;; Data Maps
(define-map comment-records
  { comment-id: (string-ascii 256) }
  {
    registrar: principal,
    registered-at: uint,
    last-excavated: uint,
    comment-text: (string-ascii 1024),
    location: (string-ascii 512),
    excavation-count: uint,
    classification: (string-ascii 32),
    is-active: bool
  }
)

(define-map excavation-reports
  { comment-id: (string-ascii 256), excavation-id: uint }
  {
    excavated-at: uint,
    excavator: principal,
    age-at-excavation: uint,
    findings: (string-ascii 1024),
    risk-level: uint
  }
)

(define-map archaeologist-profiles
  { archaeologist: principal }
  {
    total-excavations: uint,
    comments-discovered: uint,
    fossils-found: uint,
    last-excavation: uint
  }
)

(define-map assumption-warnings
  { comment-id: (string-ascii 256) }
  {
    warning-issued: bool,
    warning-level: uint,
    assumptions-found: (list 10 (string-ascii 256)),
    mitigation-suggested: (string-ascii 512)
  }
)

;; Private Functions

(define-private (calculate-age (start-block uint) (current-block uint))
  (if (>= current-block start-block)
    (- current-block start-block)
    u0
  )
)

(define-private (classify-by-age (age uint))
  (if (>= age fossil-threshold)
    "fossil"
    (if (>= age prehistoric-threshold)
      "prehistoric"
      (if (>= age ancient-threshold)
        "ancient"
        "recent"
      )
    )
  )
)

(define-private (calculate-risk-level (age uint))
  (if (>= age fossil-threshold)
    u90
    (if (>= age prehistoric-threshold)
      u70
      (if (>= age ancient-threshold)
        u50
        u20
      )
    )
  )
)

(define-private (is-fossil (age uint))
  (>= age fossil-threshold)
)

(define-private (requires-warning (age uint))
  (>= age ancient-threshold)
)

(define-private (convert-to-days (blocks uint))
  (/ blocks blocks-per-day)
)

(define-private (convert-to-weeks (blocks uint))
  (/ blocks blocks-per-week)
)

(define-private (convert-to-months (blocks uint))
  (/ blocks blocks-per-month)
)

(define-private (convert-to-years (blocks uint))
  (/ blocks blocks-per-year)
)

;; Read-only Functions

(define-read-only (get-comment-record (comment-id (string-ascii 256)))
  (ok (map-get? comment-records { comment-id: comment-id }))
)

(define-read-only (get-excavation-report (comment-id (string-ascii 256)) (excavation-id uint))
  (ok (map-get? excavation-reports { comment-id: comment-id, excavation-id: excavation-id }))
)

(define-read-only (get-archaeologist-profile (archaeologist principal))
  (ok (map-get? archaeologist-profiles { archaeologist: archaeologist }))
)

(define-read-only (get-assumption-warning (comment-id (string-ascii 256)))
  (ok (map-get? assumption-warnings { comment-id: comment-id }))
)

(define-read-only (get-total-comments)
  (ok (var-get total-comments))
)

(define-read-only (get-total-excavations)
  (ok (var-get total-excavations))
)

(define-read-only (is-service-active)
  (ok (var-get service-active))
)

(define-read-only (get-comment-age (comment-id (string-ascii 256)))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (age (calculate-age (get registered-at comment-data) stacks-block-height))
    )
    (ok {
      age-in-blocks: age,
      age-in-days: (convert-to-days age),
      age-in-weeks: (convert-to-weeks age),
      age-in-months: (convert-to-months age),
      age-in-years: (convert-to-years age),
      classification: (classify-by-age age),
      is-fossil: (is-fossil age)
    })
  )
)

;; Public Functions

(define-public (register-comment 
  (comment-id (string-ascii 256)) 
  (comment-text (string-ascii 1024))
  (location (string-ascii 512))
)
  (let
    (
      (existing-comment (map-get? comment-records { comment-id: comment-id }))
    )
    (asserts! (var-get service-active) err-unauthorized)
    (asserts! (is-none existing-comment) err-already-exists)
    (asserts! (> (len comment-text) u0) err-invalid-input)
    
    (map-set comment-records
      { comment-id: comment-id }
      {
        registrar: tx-sender,
        registered-at: stacks-block-height,
        last-excavated: stacks-block-height,
        comment-text: comment-text,
        location: location,
        excavation-count: u0,
        classification: "recent",
        is-active: true
      }
    )
    
    (var-set total-comments (+ (var-get total-comments) u1))
    (ok true)
  )
)

(define-public (excavate-comment 
  (comment-id (string-ascii 256)) 
  (findings (string-ascii 1024))
  (assumptions (list 10 (string-ascii 256)))
)
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
      (age (calculate-age (get registered-at comment-data) stacks-block-height))
      (classification (classify-by-age age))
      (risk-level (calculate-risk-level age))
      (excavation-id (get excavation-count comment-data))
      (archaeologist-data (default-to 
        { total-excavations: u0, comments-discovered: u0, fossils-found: u0, last-excavation: u0 }
        (map-get? archaeologist-profiles { archaeologist: tx-sender })
      ))
      (is-fossil-find (is-fossil age))
    )
    (asserts! (var-get service-active) err-unauthorized)
    (asserts! (get is-active comment-data) err-unauthorized)
    
    ;; Update comment record
    (map-set comment-records
      { comment-id: comment-id }
      (merge comment-data {
        last-excavated: stacks-block-height,
        excavation-count: (+ excavation-id u1),
        classification: classification
      })
    )
    
    ;; Create excavation report
    (map-set excavation-reports
      { comment-id: comment-id, excavation-id: excavation-id }
      {
        excavated-at: stacks-block-height,
        excavator: tx-sender,
        age-at-excavation: age,
        findings: findings,
        risk-level: risk-level
      }
    )
    
    ;; Update or create assumption warnings if needed
    (if (requires-warning age)
      (map-set assumption-warnings
        { comment-id: comment-id }
        {
          warning-issued: true,
          warning-level: risk-level,
          assumptions-found: assumptions,
          mitigation-suggested: "Review and update this comment or remove if obsolete"
        }
      )
      true
    )
    
    ;; Update archaeologist profile
    (map-set archaeologist-profiles
      { archaeologist: tx-sender }
      {
        total-excavations: (+ (get total-excavations archaeologist-data) u1),
        comments-discovered: (+ (get comments-discovered archaeologist-data) u1),
        fossils-found: (if is-fossil-find 
          (+ (get fossils-found archaeologist-data) u1)
          (get fossils-found archaeologist-data)
        ),
        last-excavation: stacks-block-height
      }
    )
    
    (var-set total-excavations (+ (var-get total-excavations) u1))
    (ok {
      age: age,
      classification: classification,
      risk-level: risk-level,
      warning-issued: (requires-warning age)
    })
  )
)

(define-public (archive-comment (comment-id (string-ascii 256)))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get registrar comment-data)) err-owner-only)
    (asserts! (get is-active comment-data) err-invalid-input)
    
    (map-set comment-records
      { comment-id: comment-id }
      (merge comment-data { is-active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-comment (comment-id (string-ascii 256)))
  (let
    (
      (comment-data (unwrap! (map-get? comment-records { comment-id: comment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get registrar comment-data)) err-owner-only)
    (asserts! (not (get is-active comment-data)) err-invalid-input)
    
    (map-set comment-records
      { comment-id: comment-id }
      (merge comment-data { is-active: true })
    )
    (ok true)
  )
)

(define-public (toggle-service (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set service-active active)
    (ok true)
  )
)

